(handoff             pending              orchestrator)
(handoff             unconfirmed          orchestrator)

(implementation      working              worker)
(implementation      stalled              orchestrator)
(implementation      failed               orchestrator)
(implementation      interrupted          orchestrator)
(implementation      unobservable         orchestrator)

(independent_review  requested            reviewer)
(independent_review  stalled              orchestrator)
(independent_review  failed               orchestrator)
(independent_review  interrupted          orchestrator)
(independent_review  unobservable         orchestrator)

(review_return       unconfirmed          orchestrator)
(review_return       processed            none)

(review_threads      unresolved           unknown)

(conflict            conflicting          worker)

(ci                  pending              ci)
(ci                  failed               worker)
(ci                  required_unknown     orchestrator)
(ci                  passed               none)

(merge_condition     open                 $owner)
(merge_condition     accepted             none)

(completion          report_unconfirmed   orchestrator)
(completion          confirmation_needed  orchestrator)
(completion          accepted             none)

(follow_up           open                 $owner)
(follow_up           accepted             none)

(pr                  unobservable         orchestrator)

(all                 unobservable         orchestrator)
