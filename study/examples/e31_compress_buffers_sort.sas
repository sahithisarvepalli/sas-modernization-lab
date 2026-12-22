/* EXAMPLE  : e31 - Table size and sort settings: COMPRESS, BUFSIZE, BUFNO,
 *            SORTSIZE, TAGSORT
 * SCENARIO : Practice scenario on synthetic data. A monthly member table
 *            has long, mostly blank address and comment fields. It fills
 *            the disk and the sort of it runs out of space.
 * TOPIC    : COMPRESS=CHAR/BINARY and reading the compression NOTE;
 *            BUFSIZE= and BUFNO= (page size and buffers); SORTSIZE= and
 *            TAGSORT for big sorts; reading the results from
 *            DICTIONARY.TABLES
 * SKILL    : Debug and optimize
 * SOURCES  : SAS 9.4 Data Set Options: Reference (COMPRESS=, BUFSIZE=,
 *            BUFNO=), SAS 9.4 System Options: Reference (SORTSIZE=), Base
 *            SAS 9.4 Procedures Guide (PROC SORT TAGSORT), SAS 9.4 SQL
 *            Procedure User's Guide (DICTIONARY tables), documentation.sas.com.
 * REVISION : study/revision/08_performance_tuning.md
 *
 * Purpose: Compare a table stored with and without compression, see where
 *          SAS reports the saving, and sort with TAGSORT and SORTSIZE=,
 *          checking the result is the same.
 * Inputs:  None. Step 1 makes the input. E31_N_ROWS sets the size.
 * Outputs: WORK.E31_PLAIN, WORK.E31_CHAR, WORK.E31_BIG_PAGES,
 *          WORK.E31_SIZES, WORK.E31_SORT_STD, WORK.E31_SORT_TAG.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *          Raise E31_N_ROWS (for example to 1000000) to see the effect on
 *          time and disk; compare the FULLSTIMER lines.
 *
 * EXPECTED LOG: "NOTE: Compressing data set WORK.E31_CHAR decreased size
 *          by NN percent." (the number depends on the data and the host),
 *          FULLSTIMER lines, PASS lines. No ERROR, no WARNING.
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

%let E31_N_ROWS = 200;

/* ==========================================================================
   1. Make the input
   Each row has 4 short fields and 3 long, mostly blank ones: the shape
   that compresses well.
   ========================================================================== */
data work.e31_plain;
  call streaminit(2025);
  length member_id $8 plan_cd $4 state_cd $2 addr_line2 $200
         comments $500 email $100;
  array plans{3} $4 _temporary_ ('PPO' 'HMO' 'HDHP');
  do i = 1 to &E31_N_ROWS.;
    member_id = cats('M', put(i, z7.));
    plan_cd   = plans{rand('integer', 1, 3)};
    state_cd  = 'NJ';
    premium   = round(rand('uniform') * 500, 0.01);
    email     = cats(lowcase(member_id), '@example.com');
    addr_line2 = ' ';
    /* Only every 10th member has a comment; the rest are all blanks. */
    if mod(i, 10) = 0 then comments = 'Address confirmed by phone.';
    else comments = ' ';
    output;
  end;
  drop i;
run;

/* ==========================================================================
   2. The technique
   ========================================================================== */
options fullstimer;

/* --------------------------------------------------------------------------
   2a. COMPRESS=
   -------------------------------------------------------------------------- */
/* REMEMBER: COMPRESS=CHAR (also YES) squeezes runs of repeated characters,
   such as trailing blanks in long character fields. COMPRESS=BINARY also
   works on numbers and suits wide rows with many numeric columns. It costs
   CPU on every read and write, and on narrow tables it can make the file
   BIGGER: SAS then writes a NOTE that the size increased. Look for the
   "decreased size by NN percent" NOTE before you keep it. */
data work.e31_char(compress=char);
  set work.e31_plain;
run;

/* --------------------------------------------------------------------------
   2b. BUFSIZE= and BUFNO=
   -------------------------------------------------------------------------- */
/* REMEMBER: BUFSIZE= is the page size, fixed when the table is created.
   BUFNO= is how many pages SAS holds in memory while it reads or writes;
   it applies to that one step. Bigger pages and more buffers mean fewer
   input/output calls for a sequential read, at the cost of memory. They
   rarely help a small table; measure on the real size. */
data work.e31_big_pages(bufsize=128k);
  set work.e31_plain(bufno=10);
run;

/* --------------------------------------------------------------------------
   2c. Sorting a big table: SORTSIZE= and TAGSORT
   -------------------------------------------------------------------------- */
/* REMEMBER: SORTSIZE= is the memory PROC SORT may use; past that it writes
   temporary files (utility files) to disk. TAGSORT sorts only the BY
   variables plus a pointer to each row, then fetches the rows in order.
   It needs far less temporary space when the BY variables are a small
   part of a wide row, but it is usually slower. Use it when the sort runs
   out of disk, not by default. */
proc sort data=work.e31_plain out=work.e31_sort_std;
  by plan_cd member_id;
run;

proc sort data=work.e31_plain out=work.e31_sort_tag sortsize=64m tagsort;
  by plan_cd member_id;
run;

options nofullstimer;

/* --------------------------------------------------------------------------
   2d. Read the sizes from the dictionary, not from memory
   -------------------------------------------------------------------------- */
proc sql;
  create table work.e31_sizes as
    select memname, nobs, obslen, npage, bufsize, compress, pcompress,
           filesize format=comma15.
      from dictionary.tables
      where libname = 'WORK' and memname in ('E31_PLAIN', 'E31_CHAR', 'E31_BIG_PAGES')
      order by memname;
quit;

title 'e31: size of each copy (your numbers will differ)';
proc print data=work.e31_sizes noobs;
run;
title;

/* ==========================================================================
   3. Check it
   ========================================================================== */
proc sql noprint;
  select compress into :E31_CMP trimmed
    from dictionary.tables
    where libname = 'WORK' and memname = 'E31_CHAR';
  select bufsize into :E31_BUF trimmed
    from dictionary.tables
    where libname = 'WORK' and memname = 'E31_BIG_PAGES';
quit;
%EX_ASSERT_EQ(actual=&E31_CMP., expected=CHAR, label=e31 E31_CHAR is stored compressed)
%EX_ASSERT_EQ(actual=&E31_BUF., expected=131072, label=e31 page size is 128K)

/* Compression and page size change storage, never the data. */
proc compare base=work.e31_plain compare=work.e31_char noprint;
run;
%EX_COMPARE_OK(label=e31 compressed copy has the same data)

/* TAGSORT changes how the sort works, not the result. */
proc compare base=work.e31_sort_std compare=work.e31_sort_tag noprint;
run;
%EX_COMPARE_OK(label=e31 TAGSORT gives the same order)

/* ==========================================================================
   4. WHAT BREAKS IT
   4a. Compress a narrow, all-numeric table:
         data work.e31_narrow(compress=char);
           do i = 1 to 100; x = i; output; end;
         run;
       Log: NOTE: Compressing data set WORK.E31_NARROW increased size by
            NN percent.
       Compression added overhead per row and saved nothing.

   4b. Set BUFSIZE= on the table you read, expecting it to change:
         data work.e31_copy;
           set work.e31_plain(bufsize=128k);
         run;
       BUFSIZE= only applies to a table being created, so on an input
       table it does nothing, and E31_COPY gets the default page size.
       Check DICTIONARY.TABLES. Put it on the output table instead.

   4c. A huge sort with too little work space fails with an ERROR that
       says "Insufficient space in file" and names a WORK utility file.
       Try, in order: KEEP= only needed columns, a WHERE, TAGSORT, a
       utility folder with more space (UTILLOC=, set at start-up), or
       avoid the sort (a hash or an index).
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e31.md)
   Q1. When does COMPRESS= help, when does it hurt, and how do you tell?
   Q2. A PROC SORT fails for lack of disk space. What are your options?
   Q3. What do BUFSIZE= and BUFNO= control, and would you change them
       first?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
