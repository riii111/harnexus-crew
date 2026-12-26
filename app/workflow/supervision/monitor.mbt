///|
pub async fn monitor(
  input : @workflow.MonitorInput,
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  let manifest = @store.read_regular_json(input.manifest)
  let run : Query = (argv, payload) => run_command(env, argv, payload, which~)
  let clock = () => @env.now().to_double() / 1000.0

  match input.action {
    Init => {
      let (parent, generation) = identity(manifest)
      let initial_state : Json = {
        "parent": Json::string(parent),
        "generation": Json::string(generation),
      }
      let created = @store.write_exclusive(
        input.state,
        initial_state.stringify(),
      ) catch {
        e => @failure.fail(e.user_message())
      }

      if !created {
        @failure.fail("monitor state already exists")
      }

      Json::null()
    }
    List(actor, everything, compact~) =>
      overview(
        manifest,
        @store.read_regular_json(input.state),
        run,
        clock,
        actor,
        everything,
        compact~,
        metrics=review_metrics(env),
        recheck=(parent, generation) => {
          @status.autonomy_state_command(
            env,
            parent,
            generation,
            which~,
            include_verdict=true,
          )
        },
        read_states=() => @status.state_command(env) catch { _ => Json::null() },
      )
    Run =>
      @store.with_monitor_state(input.state, state => {
        cycle(manifest, state, run, clock, value => {
          @store.write_atomic(input.state, value.stringify()) catch {
            e => @failure.fail(e.user_message())
          }
        })
      })
    ReserveDelivery(path) =>
      delivery_record(
        manifest,
        input.manifest,
        input.state,
        env,
        run,
        path,
        reserve=true,
      )
    RecordDelivery(path) =>
      delivery_record(
        manifest,
        input.manifest,
        input.state,
        env,
        run,
        path,
        reserve=false,
      )
    ListDeliveries(path) => delivery_list(manifest, input.state, env, run, path)
    Accept(task, worker) =>
      @store.with_monitor_state(input.state, state => {
        let monitor = Monitor::new(manifest, state, run, clock)

        let caller = match @environment.app_of(env) {
          T3 => env.get_nonempty("T3CODE_THREAD_ID")
          Codex => env.get_nonempty("CODEX_THREAD_ID")
        }

        if caller != Some(monitor.parent) {
          @failure.fail("accept requires the parent thread")
        }

        let repositories = monitor.repositories()
        let launch = confirmed_launch(monitor, task, worker)
        let declared = @jsonio.field(monitor.tasks, task)
        if !(declared is Null) &&
          @jsonio.field(declared, "worker") != Json::string(worker) {
          @failure.fail("manifest worker mismatch")
        }

        guard state is Object(previous) else {
          @failure.fail("invalid monitor state")
        }

        let records = match @jsonio.field(state, "acceptances") {
          Null => Map([])
          Object(items) => items.copy()
          _ => @failure.fail("invalid acceptances")
        }

        let receipt : Json = { "worker": Json::string(worker) }
        if records.get(task) is Some(existing) && existing != receipt {
          @failure.fail("acceptance worker mismatch")
        }

        if monitor.repositories() != repositories ||
          confirmed_launch(monitor, task, worker) != launch {
          @failure.fail("authorization or launch changed")
        }

        if records.get(task) is None {
          records[task] = receipt
          let next = previous.copy()
          next["acceptances"] = Json::object(records)
          @store.write_atomic(input.state, Json::object(next).stringify()) catch {
            e => @failure.fail(e.user_message())
          }
        }

        {
          "task": Json::string(task),
          "worker": Json::string(worker),
          "accepted": true,
        }
      })
  }
}

///|
async fn confirmed_launch(
  monitor : Monitor,
  task : String,
  worker : String,
) -> Json raise @failure.TaskFailed {
  let state = (monitor.run)(
    [
      "harnexus-crew",
      "state",
      "--parent",
      monitor.parent,
      "--generation",
      monitor.generation,
    ],
    None,
  )
  guard state
    is {
      "parentThreadId": String(parent),
      "autonomyGeneration": String(generation),
      "sessions": Array(sessions),
      ..
    } &&
    parent == monitor.parent &&
    generation == monitor.generation else {
    @failure.fail("crew state identity mismatch")
  }

  let launches = sessions.filter(s => {
    @jsonio.field(s, "taskId") == Json::string(task) &&
    @jsonio.field(s, "kind") == Json::string("launch")
  })

  guard launches
    is [
      { "threadId": String(actual), "pending": Null, "autonomyBound": True, .. } as launch,
    ] &&
    actual == worker &&
    !worker.is_empty() &&
    !(@jsonio.field(launch, "recordConflict") is True) else {
    @failure.fail("worker launch is missing, ambiguous or unconfirmed")
  }
  launch
}

///|
async fn Monitor::send(self : Monitor, event : Json) -> String noraise {
  let answer = (self.run)(
    ["harnexus", "observer", "event", self.observer],
    Some(event),
  ) catch {
    _ => return "unknown"
  }

  match answer {
    { "outcome": String(outcome), .. } => outcome
    _ => "unknown"
  }
}

///|
fn Report::summary(self : Report, delivery : Json) -> Json {
  let reviews = Map([])

  if self.survey.targets is Some(Object(targets)) {
    for key, target in targets {
      if target is { "review": review, .. } {
        reviews[key] = review
      }
    }
  }

  let pending = array_field(delivery, "pending")
  let incomplete = self.survey.uncertain_targets
    .values()
    .any(categories => !(categories is Some([]))) ||
    self.history is Null ||
    self.history is { "gap": True, .. } ||
    !array_field(self.history, "unknown").is_empty() ||
    !pending.is_empty() ||
    self.survey.findings.any(item => {
      let (key, reason) = item
      key.has_prefix("scope:") ||
      reason
      is ("collection_unavailable" | "unavailable" | "binding_unconfirmed") ||
      reason.has_prefix("ci_unknown:")
    })
  let fields : Map[String, Json] = {
    "findings": @json.to_json(self.survey.findings),
    "delivery": Json::array(pending.map(item => @jsonio.field(item, "outcome"))),
    "reviews": Json::object(reviews),
    "rows": Json::array(self.visible(None, false)),
    "coverage": if incomplete {
      "incomplete"
    } else {
      "observed"
    },
  }

  if self.collection_error is Some(detail) {
    fields["collectionError"] = Json::string(detail)
  }

  Json::object(fields)
}

///|
async fn cycle(
  manifest : Json,
  state : Json,
  run : Query,
  clock : () -> Double,
  save : (Json) -> Unit raise @failure.TaskFailed,
) -> Json raise @failure.TaskFailed {
  let now = clock()
  let monitor = Monitor::new(manifest, state, run, clock)
  let repositories = monitor.repositories()
  let report = monitor.report(manifest, state, now, listing=false)
  let (delivery, event) = @delivery.prepare(
    report.delivery,
    parent=monitor.parent,
    generation=monitor.generation,
    findings=report.survey.findings,
    uncertain_findings=report.uncertain,
  ) catch {
    e => @failure.fail("invalid delivery state: \{e}")
  }
  guard state is Object(previous) else {
    @failure.fail("invalid monitor state")
  }
  let next = previous.copy()
  next["decision"] = report.survey.decision
  next["history"] = report.history
  next["delivery"] = delivery
  save(Json::object(next))
  guard event is Some(payload) else { return report.summary(delivery) }
  guard payload is { "eventId": String(id), .. } else {
    @failure.fail("missing event id")
  }
  let settle = fn(outcome : String) -> Json raise @failure.TaskFailed {
    let settled = @delivery.settle(delivery, id, outcome) catch {
      e => @failure.fail("invalid reservation: \{e}")
    }
    let final_state = next.copy()
    final_state["delivery"] = settled
    save(Json::object(final_state))
    settled
  }

  try {
    if monitor.repositories() != repositories {
      @failure.fail("authorized repositories changed")
    }
  } catch {
    @failure.TaskFailed(message) => {
      ignore(settle("not_sent"))
      @failure.fail(message)
    }
  }

  report.summary(settle(monitor.send(payload)))
}
