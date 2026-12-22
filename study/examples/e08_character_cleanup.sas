/* EXAMPLE  : e08 - Character cleanup of names and IDs
 * SCENARIO : Practice scenario on synthetic data. A member roster arrives
 *            with IDs typed by hand (spaces, hyphens, lower case) and names
 *            with stray blanks, tabs and mixed case. Standardise them and
 *            validate the ID pattern: two letters then seven digits.
 * TOPIC    : STRIP, COMPBL, COMPRESS with modifiers, PRXMATCH, PROPCASE,
 *            CATX, LENGTH of character results
 * SKILL    : SAS Base data manipulation
 * SOURCES  : SAS 9.4 Functions reference (COMPRESS modifiers, PROPCASE,
 *            CATX, PRXMATCH), documentation.sas.com. The ID pattern is the
 *            one stage 01 already uses. No paper followed.
 * REVISION : study/revision/01_data_step_pdv.md
 *
 * Purpose: Clean IDs and names with the right function for each job and
 *          flag IDs that do not match the pattern.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E08_ROSTER_RAW, WORK.E08_ROSTER, WORK.E08_EXPECTED,
 *          WORK.E08_DUP_IDS.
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
   Assignments rather than DATALINES, because list input would strip the
   leading blanks and tab this example needs.
   Bad rows on purpose: ID too short (rec 4), letter O instead of zero
   (rec 5), missing ID (rec 6), and the same member twice once cleaned
   (recs 1 and 7). Rec 3's last name ends in a tab ('09'x).
   ========================================================================== */
data work.e08_roster_raw;
  length rec_seq 8 raw_id $14 last_name first_name $20;
  rec_seq = 1; raw_id = ' em-0000123 '; last_name = "  o'brien";          first_name = 'JEAN-LUC';  output;
  rec_seq = 2; raw_id = 'EM0000456';    last_name = 'MC DONALD';          first_name = 'mary  ann'; output;
  rec_seq = 3; raw_id = 'em 0000789';   last_name = 'smith' || '09'x;     first_name = 'john';      output;
  rec_seq = 4; raw_id = 'EM00001';      last_name = 'garcia';             first_name = 'ana';       output;
  rec_seq = 5; raw_id = 'EMOOOO321';    last_name = 'lee';                first_name = 'kim';       output;
  rec_seq = 6; raw_id = ' ';            last_name = 'nguyen';             first_name = 'thi';       output;
  rec_seq = 7; raw_id = 'EM0000123';    last_name = "O'BRIEN";            first_name = 'Jean-Luc';  output;
  rec_seq = 8; raw_id = 'XY1234567';    last_name = 'van der berg';       first_name = 'pieter';    output;
run;

%EX_ASSERT_ROWS(ds=work.e08_roster_raw, min=8, max=8, label=e08 raw roster)

/* ==========================================================================
   2. The technique
   ========================================================================== */
data work.e08_roster;
  set work.e08_roster_raw;
  /* Declare lengths. Without this, PROPCASE takes its argument's length and
     CATX defaults to 200 characters. */
  /* REMEMBER: Always declare LENGTH for derived character variables. CATX
     and the CAT functions default to 200; PROPCASE/UPCASE take the argument's length. */
  length id_clean $14 first_clean last_clean $20 full_name $42;

  /* COMPRESS with no characters to remove and modifiers 'kad' means KEEP
     only alphabetic and digit characters: blanks and hyphens go. */
  /* REMEMBER: COMPRESS modifiers: k = keep instead of remove; a = letters,
     d = digits, s = whitespace, w = printable. 'kad' keeps letters and digits. */
  id_clean = upcase(compress(raw_id, , 'kad'));

  /* The pattern is a constant, so SAS compiles it once for the whole step.
     Anchors ^ and $ make it match the whole value, not part of it. */
  id_valid = (prxmatch('/^[A-Z]{2}\d{7}$/', strip(id_clean)) > 0);

  /* 'kw' keeps writable characters only, which drops the tab. COMPBL turns
     runs of blanks into one; STRIP removes leading and trailing blanks.
     PROPCASE's second argument lists the characters that start a new word,
     so O'Brien and Jean-Luc come out right. */
  first_clean = propcase(strip(compbl(compress(first_name, , 'kw'))), " -'");
  last_clean  = propcase(strip(compbl(compress(last_name,  , 'kw'))), " -'");

  /* CATX strips each piece and puts one separator between non-blank ones. */
  full_name = catx(' ', first_clean, last_clean);
run;

/* Duplicates only show up after cleaning. */
proc sql;
  create table work.e08_dup_ids as
  select id_clean, count(*) as n_rows
  from work.e08_roster
  where id_valid = 1
  group by id_clean
  having count(*) > 1;
quit;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e08: cleaned roster';
proc print data=work.e08_roster noobs;
  var rec_seq raw_id id_clean id_valid first_clean last_clean full_name;
run;
title;

%EX_ASSERT_ROWS(ds=work.e08_dup_ids, min=1, max=1, label=e08 one ID appears twice after cleaning)

/* Hand-worked values. Note "Mc Donald" and "Van Der Berg": PROPCASE is not
   name-aware (question 3). */
data work.e08_expected;
  length rec_seq 8 id_clean $14 full_name $42;
  rec_seq = 1; id_clean = 'EM0000123'; id_valid = 1; full_name = "Jean-Luc O'Brien";    output;
  rec_seq = 2; id_clean = 'EM0000456'; id_valid = 1; full_name = 'Mary Ann Mc Donald';  output;
  rec_seq = 3; id_clean = 'EM0000789'; id_valid = 1; full_name = 'John Smith';          output;
  rec_seq = 4; id_clean = 'EM00001';   id_valid = 0; full_name = 'Ana Garcia';          output;
  rec_seq = 5; id_clean = 'EMOOOO321'; id_valid = 0; full_name = 'Kim Lee';             output;
  rec_seq = 6; id_clean = ' ';         id_valid = 0; full_name = 'Thi Nguyen';          output;
  rec_seq = 7; id_clean = 'EM0000123'; id_valid = 1; full_name = "Jean-Luc O'Brien";    output;
  rec_seq = 8; id_clean = 'XY1234567'; id_valid = 1; full_name = 'Pieter Van Der Berg'; output;
run;

proc compare base=work.e08_expected
             compare=work.e08_roster(keep=rec_seq id_clean id_valid full_name);
  id rec_seq;
run;
%EX_COMPARE_OK(label=e08 cleaned IDs and names vs hand-worked values)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) Concatenate with || and no LENGTH:

     data work.e08_broken_a;
       set work.e08_roster_raw;
       full_name = first_name || ' ' || last_name;
     run;

   Log: clean. full_name is $41 and reads "JEAN-LUC", thirteen blanks
   (twelve of padding plus the separator), then "  o'brien". || keeps every
   trailing blank of each piece.

   REMEMBER: In an = comparison SAS ignores trailing blanks, but leading
   blanks and case always count. STRIP and UPCASE both sides of a key match.

   (b) Compare before cleaning:

     data work.e08_broken_b;
       set work.e08_roster_raw;
       if raw_id = 'EM0000123';
     run;

   Log: clean. One row (rec 7) instead of two: rec 1 has a leading blank,
   lower case and a hyphen. Trailing blanks never matter in an = test;
   leading blanks and case always do.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e08.md)
   Q1. What is the difference between TRIM, STRIP, COMPBL and COMPRESS?
       When does each one matter?
   Q2. Why did this step declare LENGTH for full_name, and what length
       would CATX give it otherwise?
   Q3. PROPCASE turns "van der berg" into "Van Der Berg" and "MC DONALD"
       into "Mc Donald". How would you handle name particles in a real
       roster, and should you change names at all?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
