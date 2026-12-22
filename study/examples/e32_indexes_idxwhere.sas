/* EXAMPLE  : e32 - Indexes: create, check use, force or forbid, and lose them
 * SCENARIO : Practice scenario on synthetic data. Call-centre staff look up
 *            single members in a large member table many times a day. The
 *            table is rebuilt nightly, and the lookups are fast on some days
 *            and slow on others.
 * TOPIC    : Simple and composite indexes (PROC DATASETS INDEX CREATE),
 *            UNIQUE, MSGLEVEL=I, IDXWHERE=YES|NO, IDXNAME=, BY on an
 *            unsorted indexed table, DICTIONARY.INDEXES, why a rebuilt
 *            table has no index
 * SKILL    : Debug and optimize
 * SOURCES  : SAS 9.4 Language Reference: Concepts ("Understanding SAS
 *            Indexes"), SAS 9.4 Data Set Options: Reference (IDXWHERE=,
 *            IDXNAME=), Base SAS 9.4 Procedures Guide (PROC DATASETS INDEX),
 *            documentation.sas.com.
 * REVISION : study/revision/08_performance_tuning.md; see also e21
 *
 * Purpose: Build indexes, see from the log when SAS uses them, and show
 *          that rewriting a table drops them.
 * Inputs:  None. Step 1 makes the input. E32_N_ROWS sets the size.
 * Outputs: WORK.E32_MEMBERS, WORK.E32_HIT_YES, WORK.E32_HIT_NO,
 *          WORK.E32_BY_INDEX, WORK.E32_SORTED.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *          Raise E32_N_ROWS (for example to 1000000) and compare the
 *          FULLSTIMER lines of the IDXWHERE=YES and NO steps.
 *
 * EXPECTED LOG: INFO lines from MSGLEVEL=I saying which index was used (or
 *          that none was), PASS lines. No ERROR, no WARNING.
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

%let E32_N_ROWS = 200;

/* ==========================================================================
   1. Make the input: members in random order, not sorted by member_id
   ========================================================================== */
data work.e32_members;
  call streaminit(2025);
  length member_id $8 plan_cd $4 state_cd $2;
  array plans{3}  $4 _temporary_ ('PPO' 'HMO' 'HDHP');
  array states{4} $2 _temporary_ ('NJ' 'NY' 'TX' 'CA');
  do i = 1 to &E32_N_ROWS.;
    member_id = cats('M', put(i, z7.));
    plan_cd   = plans{mod(i, 3) + 1};
    state_cd  = states{mod(i, 4) + 1};
    shuffle   = rand('uniform');
    output;
  end;
  drop i;
run;

proc sort data=work.e32_members out=work.e32_members(drop=shuffle);
  by shuffle;
run;

/* The member that the lookups search for: the middle one. */
%let E32_TARGET = M%sysfunc(putn(%eval(&E32_N_ROWS. / 2), z7.));

/* ==========================================================================
   2. The technique
   2a. Create the indexes
   ========================================================================== */
/* REMEMBER: A simple index is on one column and takes that column's name.
   A composite index is on several columns and needs its own name. UNIQUE
   makes SAS refuse any row that would duplicate the key. */
proc datasets library=work nolist;
  modify e32_members;
    index create member_id / unique;
    index create plan_state = (plan_cd state_cd);
quit;

proc sql noprint;
  select count(distinct indxname) into :E32_IDX_BEFORE trimmed
    from dictionary.indexes
    where libname = 'WORK' and memname = 'E32_MEMBERS';
quit;

/* --------------------------------------------------------------------------
   2b. Does SAS use the index? Force it, forbid it
   -------------------------------------------------------------------------- */
/* REMEMBER: MSGLEVEL=I makes SAS say in the log whether it used an index
   for a WHERE or a BY. SAS decides by estimating how many rows the WHERE
   keeps: an index wins for a small share of a big table, and loses on a
   small table or a WHERE that keeps most rows. IDXWHERE=YES forces the
   index and IDXWHERE=NO forbids it, so you can time both. */
options msglevel=i fullstimer;

data work.e32_hit_yes;
  set work.e32_members(idxwhere=yes);
  where member_id = "&E32_TARGET.";
run;

data work.e32_hit_no;
  set work.e32_members(idxwhere=no);
  where member_id = "&E32_TARGET.";
run;

/* IDXNAME= picks a named index. The composite index serves a WHERE on its
   first column, or on its first columns together. */
data work.e32_plan_state;
  set work.e32_members(idxname=plan_state);
  where plan_cd = 'PPO' and state_cd = 'NJ';
run;

/* --------------------------------------------------------------------------
   2c. BY on an unsorted table with an index
   -------------------------------------------------------------------------- */
/* REMEMBER: With an index on the BY variable, a DATA step can use BY
   without sorting first: SAS reads the rows in index order. It is handy,
   but it reads rows in a random order on disk, so a sort is often faster
   when you read the whole table. */
data work.e32_by_index;
  set work.e32_members;
  by member_id;
run;

options msglevel=n nofullstimer;

proc sort data=work.e32_members out=work.e32_sorted;
  by member_id;
run;

/* --------------------------------------------------------------------------
   2d. Rebuild the table, lose the indexes
   -------------------------------------------------------------------------- */
/* REMEMBER: A DATA step that writes a table replaces it with a new file,
   and the new file has no indexes. A nightly rebuild must re-create them
   (INDEX= on the DATA statement, or PROC DATASETS after it). PROC APPEND
   and MODIFY keep them, because they change the file in place. */
data work.e32_members;
  set work.e32_members;
run;

proc sql noprint;
  select count(distinct indxname) into :E32_IDX_AFTER trimmed
    from dictionary.indexes
    where libname = 'WORK' and memname = 'E32_MEMBERS';
quit;

/* ==========================================================================
   3. Check it
   ========================================================================== */
%EX_ASSERT_EQ(actual=&E32_IDX_BEFORE., expected=2, label=e32 two indexes created)
%EX_ASSERT_ROWS(ds=work.e32_hit_yes, min=1, max=1, label=e32 lookup with the index)
%EX_ASSERT_ROWS(ds=work.e32_hit_no,  min=1, max=1, label=e32 lookup without the index)

proc compare base=work.e32_hit_yes compare=work.e32_hit_no noprint;
run;
%EX_COMPARE_OK(label=e32 same row with or without the index)

/* Reading in index order gives sorted output. */
proc compare base=work.e32_sorted compare=work.e32_by_index noprint;
run;
%EX_COMPARE_OK(label=e32 BY via the index gives sorted rows)

%EX_ASSERT_EQ(actual=&E32_IDX_AFTER., expected=0, label=e32 rebuilt table has no index)

/* ==========================================================================
   4. WHAT BREAKS IT
   4a. Add a duplicate key to a table with a UNIQUE index (run section 2a
       again first, so the index exists):
         data work.e32_dup;
           set work.e32_members(obs=1);
         run;
         proc append base=work.e32_members data=work.e32_dup;
         run;
       Log: a message that duplicate values are not allowed on index
       member_id for file E32_MEMBERS. The duplicate row is not added.
       Read the exact wording and whether it is a WARNING or an ERROR in
       your own log: it differs between PROC APPEND and a DATA step.

   4b. Wrap the indexed column in a function, after rerunning 2a:
         set work.e32_members(idxwhere=yes);
         where upcase(member_id) = "&E32_TARGET.";
       SAS cannot use an index on member_id to search upcase(member_id),
       so even IDXWHERE=YES finds no usable index, and the MSGLEVEL=I
       lines say so. Keep the column bare, and clean the value you
       compare it with instead.

   4c. BY on an unsorted table with no index (after 2d):
         data work.e32_bad; set work.e32_members; by member_id; run;
       Log: ERROR: BY variables are not properly sorted on data set
            WORK.E32_MEMBERS. (debug drill 8)
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e32.md)
   Q1. When does SAS use an index for a WHERE, and how do you check?
   Q2. A lookup was fast yesterday and slow today, after the nightly
       rebuild. What is your first guess, and how do you prove it?
   Q3. What does a composite index give you that two simple ones do not?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
