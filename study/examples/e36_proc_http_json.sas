/* EXAMPLE  : e36 - Call a REST API safely: PROC HTTP, timeout, status check,
 *            JSON libname
 * SCENARIO : Practice scenario on synthetic data. A reporting job reads a
 *            small JSON feed of claims from another team's service. When the
 *            service is slow or returns an error page, the job hangs or
 *            fails later with a confusing message about JSON.
 * TOPIC    : The JSON libname engine on a file you write yourself (works
 *            offline); PROC HTTP with TIMEOUT=, the status code in
 *            SYS_PROCHTTP_STATUS_CODE, checking before parsing, SYSLIBRC
 * SKILL    : Integration; workflow automation
 * SOURCES  : Base SAS 9.4 Procedures Guide (PROC HTTP), SAS 9.4 Global
 *            Statements: Reference (LIBNAME Statement: JSON Engine),
 *            documentation.sas.com. The live call uses the public echo
 *            service postman-echo.com, which repeats the request back.
 * REVISION : study/revision/10_modernization_integration.md; Build 6
 *
 * NEEDS INTERNET for section 2b only. Section 2a works offline. If your
 *          SAS cannot reach the internet, set E36_CALL_API=0. The JSON
 *          engine needs SAS 9.4M4 or later; TIMEOUT= on PROC HTTP needs
 *          9.4M5 or later. SAS OnDemand has both.
 *
 * Purpose: Read JSON into tables, and call an API so that a slow or failed
 *          call is caught before any parsing.
 * Inputs:  None. Step 1 writes the JSON file.
 * Outputs: File e36_claims.json in ODA_HOME (or the WORK folder);
 *          WORK.E36_CLAIMS, WORK.E36_ECHO; macro variable E36_API_STATUS.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *          ODA_HOME is read from HOME (your SAS OnDemand home folder).
 *
 * EXPECTED LOG: the PROC HTTP NOTE with status 200, ">> e36" NOTE lines,
 *          PASS lines. No ERROR, no WARNING. With E36_CALL_API=0: a NOTE
 *          that the call was skipped instead.
 */

/* ---- SETUP BEGIN: copied from study/examples/_setup.sas; edit there, then run ci/sync_example_setup.py ---- */
/* pipeline_config.sas turns on MPRINT, MLOGIC and SYMBOLGEN. Here they are off so each
   example's log shows only what that example is about. Examples that teach
   macro debugging turn them on locally. COMPRESS=NO because compressing
   tiny tables only adds "increased size" NOTEs. */
options nomprint nomlogic nosymbolgen nofullstimer
        compress=no msglevel=n validvarname=v7
        nocenter nodate nonumber linesize=132 pagesize=max;
title;
footnote;

/* %str(E)RROR resolves to ERROR when the macro runs, but the source line
   echoed in the log does not contain the word, so only real failures match
   a log search for "ERROR:". pipeline_config.sas does the same with %str(W)ARN. */

/* --------------------------------------------------------------------------
   %EX_ASSERT_ROWS
   Writes PASS as a NOTE or FAIL as an ERROR. Blank max= means no upper limit.
   Usage: %EX_ASSERT_ROWS(ds=work.e01_elig_raw, min=10, max=10, label=e01 raw)
   -------------------------------------------------------------------------- */
%macro EX_ASSERT_ROWS(ds=, min=0, max=, label=);
  %local _dsid _nobs _rc _max_txt;

  %if %length(&ds.) = 0 %then %do;
    %put %str(E)RROR: [EX_ASSERT_ROWS] ds= is required.;
    %return;
  %end;
  %if %length(&label.) = 0 %then %let label = &ds.;

  %let _dsid = %sysfunc(open(&ds.));
  %if &_dsid. = 0 %then %do;
    %put %str(E)RROR: [EX_ASSERT_ROWS] &label.: cannot open &ds..;
    %return;
  %end;

  /* NLOBS counts rows not marked deleted. It is -1 for views. */
  %let _nobs = %sysfunc(attrn(&_dsid., nlobs));
  %let _rc   = %sysfunc(close(&_dsid.));

  %if &_nobs. < 0 %then %do;
    %put %str(E)RROR: [EX_ASSERT_ROWS] &label.: &ds. is a view, so count it into a table first.;
    %return;
  %end;

  /* %EVAL does not short-circuit, so a blank max= must never reach a
     comparison. Swap in the row count itself: "n > n" is always false. */
  %if %length(&max.) = 0 %then %do;
    %let _max_txt = no limit;
    %let max = &_nobs.;
  %end;
  %else %let _max_txt = &max.;

  %if &_nobs. < &min. or &_nobs. > &max. %then
    %put %str(E)RROR: [EX_ASSERT_ROWS] FAIL &label.: &_nobs. rows, expected &min. to &_max_txt..;
  %else
    %put NOTE: [EX_ASSERT_ROWS] PASS &label.: &_nobs. rows (expected &min. to &_max_txt.).;
%mend EX_ASSERT_ROWS;

/* --------------------------------------------------------------------------
   %EX_COMPARE_OK
   Call it straight after PROC COMPARE's RUN, before any other step, because
   the next step overwrites SYSINFO.
   SYSINFO is a sum of bit flags. 1-32 are attribute differences (labels,
   formats, lengths). 64 and up mean rows, variables or values differ.
   Usage: proc compare base=work.expected compare=work.actual; id key; run;
          %EX_COMPARE_OK(label=e02 totals)
   -------------------------------------------------------------------------- */
%macro EX_COMPARE_OK(label=);
  %local _rc _data_bits;
  %let _rc = &sysinfo.;
  /* 65472 = 64+128+...+32768: every flag about rows, variables or values */
  %let _data_bits = %sysfunc(band(&_rc., 65472));

  %if &_data_bits. ne 0 %then
    %put %str(E)RROR: [EX_COMPARE_OK] FAIL &label.: SYSINFO=&_rc.. Rows, variables or values differ.;
  %else %if &_rc. ne 0 %then
    %put NOTE: [EX_COMPARE_OK] PASS &label.: data matches, attribute-only differences (SYSINFO=&_rc.).;
  %else
    %put NOTE: [EX_COMPARE_OK] PASS &label.: datasets match exactly.;
%mend EX_COMPARE_OK;

/* --------------------------------------------------------------------------
   %EX_ASSERT_EQ
   Compares two short values (counts, codes, macro results) as text, or as
   integers when both are integers.
   Usage: %EX_ASSERT_EQ(actual=&n_clients., expected=3, label=e22 clients)
   -------------------------------------------------------------------------- */
%macro EX_ASSERT_EQ(actual=, expected=, label=);
  %if %superq(actual) = %superq(expected) %then
    %put NOTE: [EX_ASSERT_EQ] PASS &label.: %superq(actual);
  %else
    %put %str(E)RROR: [EX_ASSERT_EQ] FAIL &label.: got [%superq(actual)], expected [%superq(expected)];
%mend EX_ASSERT_EQ;

%put NOTE: study/examples setup loaded.;
/* ---- SETUP END ---- */

%let ODA_HOME = %sysget(HOME);   /* your SAS OnDemand home folder (/home/u...), read from the session */

%let E36_CALL_API = 1;
%let E36_API_URL  = https://postman-echo.com/get?plan=PPO;
%let E36_TIMEOUT  = 20;    /* seconds */

/* Use ODA_HOME when it exists; otherwise the WORK folder. */
%macro e36_pick_dir;
  %global E36_DIR;
  %if %sysfunc(fileexist(&ODA_HOME.)) %then %let E36_DIR = &ODA_HOME.;
  %else %do;
    %let E36_DIR = %sysfunc(pathname(work));
    %put NOTE: >> e36 &ODA_HOME. not found, so writing to the WORK folder.;
  %end;
%mend e36_pick_dir;
%e36_pick_dir

/* ==========================================================================
   1. Make the input: a JSON file, as another team's service would send it
   Planted: C3 has a null amount, which must arrive as a missing value.
   ========================================================================== */
data _null_;
  file "&E36_DIR./e36_claims.json";
  put '[';
  put '  {"claim_id": "C1", "plan": "PPO",  "paid": 100.50},';
  put '  {"claim_id": "C2", "plan": "HMO",  "paid": 75},';
  put '  {"claim_id": "C3", "plan": "HDHP", "paid": null}';
  put ']';
run;

/* ==========================================================================
   2. The technique
   2a. Read JSON with the JSON libname engine (offline)
   ========================================================================== */
/* REMEMBER: LIBNAME ... JSON turns a JSON file into tables. A top-level
   array of objects becomes the table ROOT, one row per object, plus
   ORDINAL_ROOT. Nested objects and arrays become further tables linked by
   the ORDINAL_ variables. ALLDATA holds every value as text, one row per
   value: look there first when the layout is unclear. */
filename e36in "&E36_DIR./e36_claims.json";
libname E36IN json fileref=e36in;

proc datasets library=E36IN nolist;
  contents data=_all_ short;
quit;

data work.e36_claims;
  set E36IN.root;
  drop ordinal_root;
run;

libname E36IN clear;
filename e36in clear;

/* --------------------------------------------------------------------------
   2b. Call the API: time out, check the status, then parse
   -------------------------------------------------------------------------- */
/* REMEMBER: Check, in order: did the call finish (no timeout, no network
   error), is the status 200, does the body parse as JSON. Only then read
   it. A 404 or 500 often comes back with an HTML page: parsing that
   gives a confusing JSON error far from the real cause. */
/* REMEMBER: PROC HTTP sets SYS_PROCHTTP_STATUS_CODE when it gets a reply.
   It is an automatic macro variable, so %SYMDEL cannot delete it, and a
   value from an earlier call could make a failed call look like a success.
   Check SYSERR first: it is reset at every step, so it is always about
   this call. 0 is clean and 4 is a warning. */
%macro e36_call_api;
  %local _http_err;
  %global E36_API_STATUS;
  %let E36_API_STATUS = NOT_RUN;

  %if &E36_CALL_API. ne 1 %then %do;
    %put NOTE: >> e36 API call skipped (E36_CALL_API=&E36_CALL_API.).;
    %return;
  %end;

  filename e36resp temp;

  proc http
    url="&E36_API_URL."
    method="GET"
    timeout=&E36_TIMEOUT.
    out=e36resp;
  run;
  %let _http_err = &syserr.;

  %if (&_http_err. ne 0 and &_http_err. ne 4)
      or not %symexist(SYS_PROCHTTP_STATUS_CODE) %then %do;
    %let E36_API_STATUS = NO_REPLY;
    %put %str(E)RROR: >> e36 no reply from &E36_API_URL. (timeout or network error).;
    %return;
  %end;
  %if &SYS_PROCHTTP_STATUS_CODE. ne 200 %then %do;
    %let E36_API_STATUS = HTTP_&SYS_PROCHTTP_STATUS_CODE.;
    %put %str(E)RROR: >> e36 status &SYS_PROCHTTP_STATUS_CODE. from &E36_API_URL..;
    %return;
  %end;

  libname E36API json fileref=e36resp;
  %if &syslibrc. ne 0 %then %do;
    %let E36_API_STATUS = BAD_JSON;
    %put %str(E)RROR: >> e36 status 200 but the body is not valid JSON.;
    %return;
  %end;

  /* The echo service returns the query string in an "args" object. */
  data work.e36_echo;
    set E36API.args;
  run;
  libname E36API clear;
  filename e36resp clear;

  %let E36_API_STATUS = OK;
  %put NOTE: >> e36 API call OK.;
%mend e36_call_api;

%e36_call_api

/* ==========================================================================
   3. Check it
   ========================================================================== */
title 'e36: claims read from JSON';
proc print data=work.e36_claims noobs;
run;
title;

%EX_ASSERT_ROWS(ds=work.e36_claims, min=3, max=3, label=e36 three claims from JSON)

data work.e36_null_paid;
  set work.e36_claims;
  where claim_id = 'C3' and missing(paid);
run;
%EX_ASSERT_ROWS(ds=work.e36_null_paid, min=1, max=1, label=e36 JSON null became missing)

%macro e36_check_api;
  %if &E36_CALL_API. = 1 %then %do;
    %EX_ASSERT_EQ(actual=&E36_API_STATUS., expected=OK, label=e36 API call status)
    data work.e36_echo_ppo;
      set work.e36_echo;
      where plan = 'PPO';
    run;
    %EX_ASSERT_ROWS(ds=work.e36_echo_ppo, min=1, max=1, label=e36 echo returned plan=PPO)
  %end;
%mend e36_check_api;
%e36_check_api

/* ==========================================================================
   4. WHAT BREAKS IT
   4a. Point the URL at a page that does not exist, for example
         %let E36_API_URL = https://postman-echo.com/status/404;
       The status check stops it: "e36 status 404". Without the check, the
       next step reads E36API.args and fails with a message about a
       missing table, which hides the real cause.

   4b. Set %let E36_TIMEOUT = 1; and point the URL at a slow endpoint,
       for example https://postman-echo.com/delay/5 (waits 5 seconds).
       PROC HTTP gives up after 1 second with an ERROR, and the macro
       reports NO_REPLY. Without TIMEOUT=, a hung service hangs the job.

   4c. Put a token in the URL or a header in the program. Read it from an
       environment variable (%SYSGET) or a protected file instead, and
       never write it to the log.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e36.md)
   Q1. How do you call a REST API from SAS and make the job safe when the
       service is down or slow?
   Q2. How does the JSON libname engine lay out nested JSON?
   Q3. Where do you keep an API token, and how do you keep it out of the
       log?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
