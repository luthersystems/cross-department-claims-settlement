# Claim Settlement Phylum

The phylum settles one insurance claim per run of a single defflow,
`claim`, in [claim.lisp](claim.lisp).  The run id is the claim id.

## Why one defflow

The process waits on 16 connector replies and 3 people or systems.  Before,
it was five workflows on a hand-built state machine, with a stage per state
and an entry point per workflow.  defflow keeps the run's locals between
transactions, refuses an input the run is not waiting for, and keys each
connector request for idempotency.  So the process reads top to bottom in
`claim.lisp`, and none of that machinery is in this repo.

## Files

| File | What it holds |
| --- | --- |
| [main.lisp](main.lisp) | Package, the service name and version for the router's `init` and `healthcheck` (`router:set-service-info`), and the load order |
| [claim-steps.lisp](claim-steps.lisp) | Demo settings, and for each step a function that builds the connector event and one that reads the reply |
| [claim.lisp](claim.lisp) | The `claim` flow and its `reply` macro |
| [claim-steps_test.lisp](claim-steps_test.lisp) | Unit tests of each builder and reader |
| [claim_test.lisp](claim_test.lisp) | Flow tests that drive whole runs |
| [claim_testhelpers.lisp](claim_testhelpers.lisp) | The mocked replies and a driver for the flow tests |

Tests and test helpers are not in the phylum zip (`common.phylum.mk`).

## The steps

```mermaid
flowchart TD
  start((start)) --> oracle[Oracle: claim record]
  oracle --> equifax[Equifax: screen claimant]
  equifax --> teams[Teams: open thread]
  teams --> gw[Guidewire: claim status]
  gw --> policy[MySQL: active policy]
  policy --> iddoc[SharePoint: ID document]
  iddoc --> approve[Guidewire: approve]
  approve --> esign[eSignature: contract]
  esign --> sf[Salesforce: invoice record]
  sf --> email[Email: finance]
  email --> signed{{input contract-signed}}
  signed --> zoho[Zoho: invoice]
  zoho --> doc[SharePoint: settlement document]
  doc --> snow[ServiceNow: incident]
  snow --> notice[Teams: payment request]
  notice --> approved{{input payment-approved}}
  approved --> status{{input payment-status}}
  status -- pending --> status
  status -- rejected --> rejected((payment rejected))
  status -- approved --> d365[D365FO: payment journal]
  d365 --> sap[SAP HANA: payment record]
  sap --> paid((paid))
```

Each connector step goes through the `reply` macro.  It sends the event,
waits, and calls the step's reader on the reply.  A reader raises
`bad-reply` when the reply lacks what a later step needs, and the macro
fails the run with that reason.  Without the macro the error would fail
the reply's transaction; the hub does not resend a reply, so the run
would wait until its one-hour connector timeout and fail with a bare
"timeout".

Rules the steps apply:

- A start request needs `policy_id`, `oracle_claim_id`, `guidewire_claim_id`,
  `invoice_amount`, `signer_name`, `signer_email`,
  `settlement_document_item_id` and `settlement_document_filename`.
  Without them the start is rejected and no run is written.
- The settlement document is the SharePoint file the start request
  names, in the demo document library.  A request that names the ID
  document there is rejected: the demo once fetched the ID document
  twice and gave it to ServiceNow as the settlement document (#37).
  When SharePoint names the file it read, it must be that file.  The
  ServiceNow incident names the file for its reviewers.
- The Oracle lookup asks for the claim the request names
  (`oracle_claim_id`) on the request's policy, and the reply must be that
  one row.  The flow once took whichever claim on the policy Oracle
  returned first (#39).
- The Oracle claim `STATUS` must be `Open`.  A claim Oracle has closed
  fails the run even when Guidewire says Open (#39).
- The invoice may not exceed the Oracle claim `AMOUNT` or the policy's
  `COVERAGE_LIMIT`; both apply, so the lower one wins.  A cap that is
  missing or not a number fails the run too.  Both checks run before
  Guidewire marks the claim for settlement.  Amounts are compared as
  decimals (the substrate `decimal` package), so a cap's extra decimal
  places count exactly.
- The phylum records, in its state, the amount settled on each Oracle
  claim and each policy (`cdcs:settled:claim:<id>` and
  `cdcs:settled:policy:<id>`, as decimal text).  The claim amount and the
  coverage limit apply to the invoice plus that amount, so two starts
  for one claim with different request keys cannot each pay it in full
  (#39).  A run records its invoice in one transaction just before it
  asks the payment team to approve, checking the caps again.  A payment
  ABS rejects, or a payment notice Teams says it did not post, gives the
  amount back.  A notice that times out or meets a hub error keeps it,
  as does a payment status the flow does not know (the run ends with
  decision `payment status <status>`).  A run that fails or is cancelled after the notice went keeps
  its amount recorded, because the payment may already be with ABS.  No
  endpoint releases such an amount yet.  Two runs in flight for one
  claim both pass the early checks and only one passes the reservation;
  on Fabric the loser's reservation is invalidated at commit, so that run
  waits out its connector timeout (see "Settled amounts" in
  claim-steps.lisp).
- The mocked Oracle always returns claim CLM-4567 for 2500.00, so a
  network settles it once: run the integration tests again on a fresh
  network (`make down up`), not on the one they already paid on.
- The Guidewire claim must be `Open`, `UnderReview` or `Approved`.
  `Rejected`, `Closed` and any status the flow does not know fail the
  run.
- The Equifax screening passes when the status is `Clear` with no PEP or
  embargo hit.  Otherwise the Teams thread says why, and the claim goes
  on: the review happens in Teams.
- The ID document must name the claim id that Oracle returned.
- Every SQL value is a bound arg (`:1` for Oracle, `?` for MySQL and SAP
  HANA), never SQL text, so no value needs quoting.
- The flow needs connectorhub v0.0.32 or later, which reads the connectorhub
  collection. Hubs before v0.0.29.SNAPSHOT.13 also
  drop bound args and refuse Zoho `create_invoice` and ServiceNow
  `create_incident`.

## Endpoints

defflow generates them:

| Endpoint | Args |
| --- | --- |
| `claim_start` | `request_key req` |
| `claim_get` | `run_id` |
| `claim_contract_signed` | `run_id input gen [request_key]` |
| `claim_payment_approved` | `run_id input gen [request_key]` |
| `claim_payment_status` | `run_id input gen [request_key]` |

Starts and inputs are taken from `Org1MSP` only.  An input needs the
run's current `gen`, so the portal reads `claim_get` before it sends one
(see [portal/oracle/endpoints.go](../portal/oracle/endpoints.go)).
`claim_get` exposes the claim's request with its defaults as
`vars.claim`.

## Testing

```sh
make test
```

This runs `shirotester unit-tests --verbose .` in the substrate
`SHIROTESTER_VERSION` image.  The flow tests use `flow-test` from
substrate: `flow-test:reply` answers the connector step a run waits at,
and `flow-test:input` sends an input with the run's current generation.
To see the flow as a graph:

```sh
shirotester flow-graph .
```
