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
    List(actor, everything) =>
      overview(
        manifest,
        @store.read_regular_json(input.state),
        run,
        clock,
        actor,
        everything,
        metrics=review_metrics(env),
      )
    Run =>
      @store.with_monitor_state(input.state, state => {
        cycle(manifest, state, run, clock, value => {
          @store.write_atomic(input.state, value.stringify()) catch {
            e => @failure.fail(e.user_message())
          }
        })
      })
  }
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
