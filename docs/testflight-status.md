# External TestFlight status

Dispatch iOS TestFlight external status on main and approve the release-publish job.
The workflow reads the processed iOS build pinned in `LumaExternalStatus::BUILD` for the
bundle and version enforced by `LumaTestFlightAccess`. It never submits a review or sends an
invitation. The job has read-only repository permissions. The Apple requests only use GET.

Inspect testflight-external-status for the external and internal states, beta review, and
metadata checks. A missing external group in the included data does not rule out individual
assignment. Presence checks cannot confirm that metadata is correct. A failed optional
lookup returns an error instead of declaring the value absent. An unreadable external
state fails the job. No raw response, contact information or credentials go into the receipt.
