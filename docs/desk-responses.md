# Desk responses (development contract)

This interface requires a host and running bridge with Desk protocol 1. It remains disabled for deployed use until host integration is verified. The examples use isolated test inputs.

A report question is display data. Only the parent can register an answerable snapshot, and a UI must obtain that registration before enabling input. The host associates the snapshot with the saved report revision, worker and question content. A later report update invalidates it. The snapshot revision is distinct from both the integer report revision and Desk's read-state revision.

All examples use fictitious identifiers. The CLI receives one JSON object on stdin and returns JSON. The host registration-read contract is agreed.

## Obtain the registered snapshot

```sh
harnexus-crew desk-get < request.json
```

```json
{"parentThreadId":"parent","generation":"generation","taskId":"research"}
```

A registered result has the following shape:

```json
{
  "status": "registered",
  "parentThreadId": "parent",
  "generation": "generation",
  "taskId": "research",
  "workerThreadId": "worker",
  "revision": "registered-snapshot-1",
  "reportRevision": 3,
  "expiresAt": "2099-01-02T00:00:00Z",
  "questions": [
    {"id":"method","text":"Which method?","options":["A","B"],"expiresAt":"2099-01-01T00:00:00Z","consumed":false}
  ]
}
```

The parent ID is the Desk worker ID for parent-only work, whose saved report has `workerThreadId: null`. An unregistered, expired, stopped, stale, consumed or unconfirmed registration must not enable an answer. Unavailable registrations return only `{"status":"unregistered"}`, `{"status":"expired"}`, `{"status":"stopped"}` or `{"status":"stale"}`; a host read failure returns a nonzero exit code. Failure to read the host is different from an absent registration. Even an available result is a snapshot: the host rechecks authority, report version, registration, expiry and consumption when accepting and immediately before writing a response.

## Parent registration

Only the parent registers an explicit, time-limited snapshot. The `reportRevision` below is the integer returned by the saved report store. Questions and choices must agree with the person's questions in that report. Assigned tasks use the worker payload; parent-only tasks use the parent's self-report. Options are compared in order by their text, and duplicate option text is refused.

```sh
harnexus-crew desk-register < registration.json
```

```json
{
  "parentThreadId":"parent", "generation":"generation", "taskId":"research",
  "workerThreadId":"worker", "revision":"registered-snapshot-1", "reportRevision":3,
  "expiresAt":"2099-01-02T00:00:00Z",
  "questions":[{"id":"method","text":"Which method?","options":["A","B"],"expiresAt":"2099-01-01T00:00:00Z"}]
}
```

## Send and inspect one operation

```sh
harnexus-crew desk-send < response.json
harnexus-crew desk-status < status.json
```

```json
{
  "parentThreadId":"parent", "generation":"generation", "taskId":"research",
  "workerThreadId":"worker", "revision":"registered-snapshot-1", "reportRevision":3,
  "eventId":"answer-operation-1",
  "response":{"kind":"answer","questionId":"method","option":"A"}
}
```

For supplementary information, use `{"kind":"consultation","text":"..."}` with at most 64,000 UTF-16 code units after trimming. It is reference material, not authorization. The only destination is the registered parent. Neither response kind expands the grant, authorizes a merge or sends to a worker.

Sending additionally requires the explicit environment setting `HARNEXUS_CREW_DESK_SEND=1`. Keep it disabled until the host integration is verified. Crew persists an operation before invoking the host and serializes attempts per task. A previous unresolved operation blocks a different event. When an earlier operation is confirmed `not_sent` and its registration is superseded, the new registration may accept a distinct answer or consultation. An answer to the same question and a consultation with the same trimmed text still cannot be resent under another event ID.

The status input is `{"parentThreadId":"parent","generation":"generation","eventId":"answer-operation-1"}`. The host's `done` is a transport acknowledgement, not proof that the parent completed a turn. `pending` and `unknown` require reconciliation without resending. Retry a confirmed `not_sent` only with the exact original input and event ID; do not turn an ambiguous delivery into a new operation. The host retains question consumption across snapshot invalidation and revisions.

Crew requires an explicit `deskProtocol: 1` capability from a host and running bridge that support report-revision binding. Missing, unknown or failed capability checks reject registration and sending. Existing report viewing remains available.

A successful `desk-send` or `desk-status` exits zero with `{ "parentThreadId": "parent", "generation": "generation", "eventId": "answer-operation-1", "outcome": "done" }`. The outcome is `done`, `pending`, `unknown` or `not_sent`; `desk-status` can additionally return `not_recorded`. A nonzero exit, malformed output, identity mismatch or transport failure is unconfirmed; inspect the original event without resending.
