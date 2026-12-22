/* EXAMPLE  : e15 - Dedup claims in one pass without sorting
 * SCENARIO : Practice scenario on synthetic data. A claims feed resends the
 *            same claim as its status changes. One consumer wants the first
 *            version of each claim in feed order; another wants the latest
 *            version; a third wants only claims whose latest status is OPEN.
 * TOPIC    : Hash ADD() and REPLACE() for dedup, OUTPUT() to write a hash,
 *            ORDERED:, hash iterator (HITER) FIRST()/NEXT()
 * SKILL    : SAS Base data manipulation; debug and optimize
 * SOURCES  : SAS 9.4 Component Objects: Reference (hash ADD, REPLACE,
 *            OUTPUT; hash iterator FIRST, NEXT), documentation.sas.com.
 * REVISION : study/revision/03_combining_data.md
 *
 * Purpose: Keep first or last row per key without PROC SORT, and walk a
 *          hash with an iterator.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E15_FEED, WORK.E15_FIRST, WORK.E15_LAST, WORK.E15_OPEN_LAST.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: no ERROR, no WARNING; PASS lines from the checks.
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

/* ==========================================================================
   1. Make the input
   load_seq is feed order. Bad rows on purpose: CL0003 sent three times,
   CL0001, CL0002 and CL0004 twice, and one row with no claim_id.
   ========================================================================== */
data work.e15_feed;
  infile datalines dsd truncover;
  input load_seq claim_id :$6. status :$8. paid_amt;
datalines;
1,CL0003,OPEN,100
2,CL0001,OPEN,250
3,CL0002,OPEN,75
4,CL0003,PAID,100
5,CL0004,OPEN,300
6,CL0001,PAID,250
7,CL0005,OPEN,50
8,CL0003,ADJUSTED,90
9,,OPEN,10
10,CL0006,OPEN,500
11,CL0004,DENIED,0
12,CL0002,OPEN,75
;
run;

%EX_ASSERT_ROWS(ds=work.e15_feed, min=12, max=12, label=e15 raw feed)

/* ==========================================================================
   2. The technique
   2a. First version per claim, in feed order
   ========================================================================== */
/* REMEMBER: A hash dedup needs no sort, keeps the input order, and its
   memory grows with the number of distinct keys, not rows. */
data work.e15_first;
  if _n_ = 1 then do;
    declare hash h_seen();
    h_seen.defineKey('claim_id');
    h_seen.defineDone();
  end;
  set work.e15_feed;
  where not missing(claim_id);
  /* ADD returns 0 when the key is new and non-zero when it is already
     there. Testing the return code keeps a repeat from being an ERROR. */
  if h_seen.add() = 0 then output;
run;

/* --------------------------------------------------------------------------
   2b. Latest version per claim, written straight from the hash
   REPLACE adds a new key or overwrites an existing one, so after the last
   row each key holds its latest version. ORDERED:'a' makes OUTPUT() write
   in ascending key order.
   -------------------------------------------------------------------------- */
data _null_;
  if _n_ = 1 then do;
    if 0 then set work.e15_feed;
    declare hash h_last(ordered: 'a');
    h_last.defineKey('claim_id');
    h_last.defineData('claim_id', 'load_seq', 'status', 'paid_amt');
    h_last.defineDone();
  end;
  set work.e15_feed end=last;
  where not missing(claim_id);
  rc = h_last.replace();
  if last then rc = h_last.output(dataset: 'work.e15_last');
run;

/* --------------------------------------------------------------------------
   2c. Walk a hash with an iterator
   One loop of the DATA step: load, iterate, STOP. HITER visits every item
   in hash order and copies its data into the PDV.
   -------------------------------------------------------------------------- */
/* REMEMBER: Key variables are not data unless you list them in DEFINEDATA.
   To get the key back out (OUTPUT(), an iterator), name it in both. */
data work.e15_open_last (keep=claim_id status paid_amt);
  if 0 then set work.e15_last;
  declare hash h(dataset: 'work.e15_last', ordered: 'a');
  h.defineKey('claim_id');
  h.defineData('claim_id', 'status', 'paid_amt');
  h.defineDone();
  declare hiter hi('h');

  rc = hi.first();
  do while (rc = 0);
    if status = 'OPEN' then output;
    rc = hi.next();
  end;
  stop;
run;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e15: first version per claim (feed order)';
proc print data=work.e15_first noobs;
run;

title 'e15: latest version per claim';
proc print data=work.e15_last noobs;
run;
title;

%EX_ASSERT_ROWS(ds=work.e15_first,     min=6, max=6, label=e15 first version per claim)
%EX_ASSERT_ROWS(ds=work.e15_last,      min=6, max=6, label=e15 latest version per claim)
/* Latest OPEN: CL0002 (rec 12), CL0005, CL0006. */
%EX_ASSERT_ROWS(ds=work.e15_open_last, min=3, max=3, label=e15 claims whose latest status is OPEN)

/* Cross-check both against the sort-based answers. */
proc sort data=work.e15_feed(where=(not missing(claim_id))) out=work.e15_sort_first nodupkey;
  by claim_id;
run;
proc sort data=work.e15_first out=work.e15_first_by_key;
  by claim_id;
run;
proc compare base=work.e15_sort_first compare=work.e15_first_by_key;
  id claim_id;
run;
%EX_COMPARE_OK(label=e15 hash first vs NODUPKEY)

proc sort data=work.e15_feed(where=(not missing(claim_id))) out=work.e15_sorted;
  by claim_id load_seq;
run;
data work.e15_sort_last;
  set work.e15_sorted;
  by claim_id;
  if last.claim_id;
run;
proc compare base=work.e15_sort_last compare=work.e15_last;
  id claim_id;
run;
%EX_COMPARE_OK(label=e15 hash last vs sort + LAST.)

/* ==========================================================================
   4. WHAT BREAKS IT
   Call ADD without using its return code:

     data work.e15_broken;
       if _n_ = 1 then do;
         declare hash h_seen();
         h_seen.defineKey('claim_id');
         h_seen.defineDone();
       end;
       set work.e15_feed;
       h_seen.add();
     run;

   Log: ERROR: Duplicate key.  at the first repeat (CL0003, row 4), with a
   PDV dump. Even where the step carries on, the output has every row,
   because nothing used the result of ADD to filter. Check how many
   "Duplicate key" errors your release prints and whether it stops.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e15.md)
   Q1. How do you keep the first and the last row per key with a hash, and
       why is neither one a sort?
   Q2. What is a hash iterator for, and why does the iterator step end with
       STOP?
   Q3. The feed is 50 million rows with 40 million distinct claim IDs.
       Would you still use a hash for the dedup? What would you check?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
