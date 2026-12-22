/* EXAMPLE  : e09 - Plan codes to descriptions and age bands
 * SCENARIO : Practice scenario on synthetic data. An enrollment file holds
 *            plan codes, coverage tiers and ages. Reports need plan names
 *            from a reference table, age bands, and a numeric tier code.
 * TOPIC    : PROC FORMAT VALUE and INVALUE, CNTLIN= formats from a table
 *            (with an OTHER row), PUT vs INPUT
 * SKILL    : SAS Base data manipulation; workflow automation (data-driven
 *            lookups)
 * SOURCES  : Base SAS Procedures Guide, PROC FORMAT (VALUE, INVALUE,
 *            CNTLIN=, "Input Control Data Set"), documentation.sas.com.
 *            No paper followed.
 * REVISION : study/revision/03_combining_data.md (formats as a lookup)
 *
 * Purpose: Build a lookup format from a reference table, hand-code a range
 *          format and an informat, and use PUT and INPUT the right way.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: Formats $PLANDS, AGEBAND and informat TIERNUM in WORK.FORMATS;
 *          WORK.E09_PLAN_REF, WORK.E09_PLAN_CNTLIN, WORK.E09_MEMBERS,
 *          WORK.E09_DECODED, WORK.E09_EXPECTED.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: no ERROR, no WARNING. A PROC SORT NOTE about one deleted
 *          duplicate observation is expected.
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
   Bad rows on purpose: the reference table lists PPO twice; members have
   lower-case codes, an unknown plan, a blank plan, an unknown tier, a
   missing age, and ages of -3 and 130.
   ========================================================================== */
data work.e09_plan_ref;
  infile datalines dsd truncover;
  input plan_cd :$4. plan_desc :$40.;
datalines;
PPO,Preferred Provider Org
HMO,Health Maintenance Org
HDHP,High Deductible Health Plan
EPO,Exclusive Provider Org
PPO,Preferred Provider (old name)
;
run;

data work.e09_members;
  infile datalines dsd truncover;
  input member_id :$4. plan_cd :$4. tier :$4. age;
datalines;
M01,PPO,EE,34
M02,hmo,ES,27
M03,HDHP,fam,61
M04,XYZ,EC,45
M05,EPO,EE,
M06,HMO,XX,19
M07,PPO,EC,-3
M08,HDHP,ES,130
M09,,EE,70
;
run;

%EX_ASSERT_ROWS(ds=work.e09_plan_ref, min=5, max=5, label=e09 plan reference)
%EX_ASSERT_ROWS(ds=work.e09_members,  min=9, max=9, label=e09 members)

/* ==========================================================================
   2. The technique
   2a. Format from a table (CNTLIN=)
   A repeated start value makes PROC FORMAT fail, so dedupe first. NODUPKEY
   keeps the first row per key, so the current name wins.
   ========================================================================== */
/* REMEMBER: A CNTLIN table needs FMTNAME, START, LABEL, TYPE, and START
   must be unique per format. HLO='O' is the OTHER range. */
proc sort data=work.e09_plan_ref out=work.e09_plan_ref_dedup nodupkey;
  by plan_cd;
run;
%EX_ASSERT_ROWS(ds=work.e09_plan_ref_dedup, min=4, max=4, label=e09 plan reference deduped)

/* CNTLIN needs FMTNAME, START, LABEL and TYPE ('C' = character). A row
   with HLO='O' is the OTHER range, so unknown codes get a label instead of
   printing the raw code. */
data work.e09_plan_cntlin;
  length fmtname $8 type $1 start $4 label $40 hlo $1;
  set work.e09_plan_ref_dedup end=last;
  retain fmtname 'PLANDS' type 'C';
  start = plan_cd;
  label = plan_desc;
  hlo   = ' ';
  output;
  if last then do;
    start = ' ';
    label = 'Unknown plan';
    hlo   = 'O';
    output;
  end;
  keep fmtname type start label hlo;
run;

proc format cntlin=work.e09_plan_cntlin;
run;

/* --------------------------------------------------------------------------
   2b. Hand-coded range format and informat
   LOW does not include missing for numeric formats, so missing needs its
   own range. Ranges may not overlap; two ranges can share a label.
   -------------------------------------------------------------------------- */
/* REMEMBER: In a numeric format, LOW does not include missing. Give
   missing its own range ( . = 'Missing' ). */
proc format;
  value ageband
    .          = 'Missing age'
    low  -<  0 = 'Check age'
    0    -< 26 = 'Under 26'
    26   -< 40 = '26-39'
    40   -< 55 = '40-54'
    55   -< 65 = '55-64'
    65   -< 120 = '65 and over'
    120 - high = 'Check age';

  /* An INVALUE turns text into a value on the way in. UPCASE and JUST make
     ' fam' and 'FAM' read the same. */
  invalue tiernum (upcase just)
    'EE'  = 1
    'ES'  = 2
    'EC'  = 3
    'FAM' = 4
    other = .;
run;

/* --------------------------------------------------------------------------
   2c. Use them
   PUT(value, format.) always returns character.
   INPUT(text, informat.) returns whatever the informat produces: numeric
   here.
   -------------------------------------------------------------------------- */
data work.e09_decoded;
  set work.e09_members;
  length plan_desc $40 age_band $12;
  /* REMEMBER: PUT always returns character. INPUT returns whatever the
     informat makes. VALUE builds a format (for PUT), INVALUE an informat (for INPUT). */
  plan_desc = put(upcase(plan_cd), $plands.);
  age_band  = put(age, ageband.);
  tier_num  = input(tier, tiernum.);
run;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e09: decoded members';
proc print data=work.e09_decoded noobs;
run;

/* Applying the format directly skips the UPCASE, so M02's 'hmo' prints as
   'Unknown plan' here. Formats match the stored value exactly. */
title 'e09: the same table, formats applied at print time only';
proc print data=work.e09_members noobs;
  format plan_cd $plands. age ageband.;
run;
title;

data work.e09_expected;
  infile datalines dsd truncover;
  length member_id $4 plan_desc $40 age_band $12;
  input member_id plan_desc age_band tier_num;
datalines;
M01,Preferred Provider Org,26-39,1
M02,Health Maintenance Org,26-39,2
M03,High Deductible Health Plan,55-64,4
M04,Unknown plan,40-54,3
M05,Exclusive Provider Org,Missing age,1
M06,Health Maintenance Org,Under 26,
M07,Preferred Provider Org,Check age,3
M08,High Deductible Health Plan,Check age,2
M09,Unknown plan,65 and over,1
;
run;

proc compare base=work.e09_expected
             compare=work.e09_decoded(keep=member_id plan_desc age_band tier_num);
  id member_id;
run;
%EX_COMPARE_OK(label=e09 decoded values vs hand-worked values)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) INPUT with a format instead of an informat:

     data work.e09_broken_a;
       set work.e09_members;
       plan_desc = input(plan_cd, $plands.);
     run;

   Log: ERROR 48-59: The informat $PLANDS was not found or could not be
        loaded.
   VALUE makes a format (for PUT); INVALUE makes an informat (for INPUT).

   (b) CNTLIN straight from the reference table, without the dedupe:

     data work.e09_cntlin_bad;
       set work.e09_plan_ref;
       retain fmtname 'PLANDS' type 'C';
       rename plan_cd = start plan_desc = label;
     run;
     proc format cntlin=work.e09_cntlin_bad;
     run;

   Log: ERROR: This range is repeated, or values overlap: PPO-PPO.
   (wording can vary by release). The old $PLANDS stays in place, so later
   steps quietly use the previous version.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e09.md)
   Q1. When would you build a format with CNTLIN= instead of typing a VALUE
       statement, and what columns does the CNTLIN table need?
   Q2. What is the difference between PUT and INPUT? What type does each
       return, and what does "format" vs "informat" mean for each?
   Q3. A plan lookup could be a format, a MERGE, a hash or a SQL join. Why
       might you pick a format, and when would it be the wrong choice?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
