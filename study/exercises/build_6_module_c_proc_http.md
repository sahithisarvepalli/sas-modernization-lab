# Build 6: Module C, PROC HTTP With Timeout, Status Check, and JSON

**Goal:** call a REST endpoint safely: time out, check the status code, parse the JSON with the
JSON libname engine, and write any failure to `%AUDIT_LOG`.

**Why it matters:** SAS jobs increasingly call, and are called by, other services. Revision topic: [10](../revision/10_modernization_integration.md).

## Where

- [`sas_code/modules/module_c_api_reporting/main.sas`](../../sas_code/modules/module_c_api_reporting/main.sas)
  (already calls an echo service without checks)

## Hints

1. `PROC HTTP` options: `TIMEOUT=`, `HEADEROUT=`; the status code is in
   `&SYS_PROCHTTP_STATUS_CODE`.
2. Check the status before parsing. A 200 with an empty or non-JSON body is still a failure.
3. `libname resp json fileref=response;` then look at `resp.alldata` and the generated tables.
4. Keep the URL in a macro variable that the caller can override (already started in the stub).
5. The stub's open-code `%if` already uses `%do; ... %end;`. Keep that pattern for every new
   check (see [drill 7](../debug_drills/answers.md#7-open-code-if-without-do)), or wrap the logic in a macro.

## Acceptance Criteria

- [ ] Success path: status 200, JSON parsed into a dataset, one SUCCESS line in the audit log.
- [ ] Failure paths, each logged as ERROR with the reason: timeout, non-200 status, body not JSON.
- [ ] No credentials in code; any token comes from an environment variable.
- [ ] Static checks pass.

**Suggested commit message:** `module-c: PROC HTTP with timeout, status check, JSON libname, audit log`
