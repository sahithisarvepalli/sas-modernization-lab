/* EXAMPLE  : e33 - Push the work to the database: explicit and implicit
 *            pass-through, SASTRACE (pattern only)
 * SCENARIO : Practice scenario on synthetic data. A monthly job pulls
 *            every claim from a database table into SAS, then summarises
 *            it. Pulling all rows takes most of the run time. The summary
 *            could run in the database and send back a few rows.
 * TOPIC    : Explicit pass-through (CONNECT TO ... / CONNECTION TO /
 *            EXECUTE ... BY), implicit pass-through through a LIBNAME,
 *            SASTRACE to see the SQL sent to the database, what stops a
 *            query from being passed down
 * SKILL    : Integration; debug and optimize
 * SOURCES  : SAS/ACCESS 9.4 for Relational Databases: Reference ("SQL
 *            Pass-Through Facility", "Passing Joins and WHERE Clauses to
 *            the DBMS", SASTRACE= and SASTRACELOC= system options),
 *            documentation.sas.com.
 * REVISION : study/revision/10_modernization_integration.md
 *
 * PATTERN ONLY: SAS OnDemand has no database to connect to, so the
 *          database code is inside %e33_db_demo and only runs when you set
 *          E33_HAVE_DB=1 and fill in your own connection. What runs by
 *          default is the same query on WORK tables: the reference result
 *          you would compare the database result against.
 *
 * Purpose: Show the two pass-through styles side by side, how to see what
 *          SAS sent to the database, and how to check the result.
 * Inputs:  None. Step 1 makes WORK copies of the "database" tables.
 * Outputs: WORK.E33_CLAIMS, WORK.E33_MEMBERS, WORK.E33_REF_SUMMARY.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: ">> e33" NOTE saying the database part was skipped, PASS
 *          lines. No ERROR, no WARNING.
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

/* Set to 1 only where a SAS/ACCESS engine and a database are available.
   Credentials come from an authentication domain set up by the SAS
   administrator, never typed into the program. */
%let E33_HAVE_DB     = 0;
%let E33_ENGINE      = odbc;
%let E33_DSN         = claims_dw;
%let E33_AUTHDOMAIN  = ClaimsDWAuth;
%let E33_SCHEMA      = practice;

/* ==========================================================================
   1. Make the input: WORK copies of the two database tables
   ========================================================================== */
data work.e33_members;
  input member_id $ plan_cd $;
datalines;
M1 PPO
M2 HMO
M3 PPO
M4 HDHP
;
run;

data work.e33_claims;
  input claim_id $ member_id $ paid_month :yymmn6. paid_amt;
  format paid_month yymmn6.;
datalines;
C1 M1 202501 100
C2 M1 202501 50
C3 M2 202501 70
C4 M3 202502 30
C5 M3 202501 20
C6 M4 202501 10
C7 M2 202502 90
;
run;

/* ==========================================================================
   2. The technique
   2a. The reference query on WORK: January paid by plan
   ========================================================================== */
proc sql;
  create table work.e33_ref_summary as
    select m.plan_cd, count(*) as n_claims, sum(c.paid_amt) as total_paid
      from work.e33_claims as c
           inner join work.e33_members as m
           on c.member_id = m.member_id
      where c.paid_month = '01JAN2025'd
      group by m.plan_cd
      order by m.plan_cd;
quit;

/* --------------------------------------------------------------------------
   2b. The same query in the database (runs only with E33_HAVE_DB=1)
   -------------------------------------------------------------------------- */
/* REMEMBER: Explicit pass-through: CONNECT TO opens a connection and the
   query inside CONNECTION TO ( ... ) is sent to the database as written,
   in the DATABASE's SQL dialect. SAS only receives the result rows.
   EXECUTE ( ... ) BY runs a statement that returns no rows (DDL, DELETE,
   a stored procedure). */
/* REMEMBER: Implicit pass-through: point a LIBNAME at the database and
   write normal PROC SQL. SAS translates what it can into database SQL.
   If something cannot be translated (a SAS-only function, a user format
   in the WHERE, a join to a WORK table) SAS may pull all the rows and do
   that part itself, which is the slow case. SASTRACE shows which happened. */
%macro e33_db_demo;
  %if &E33_HAVE_DB. ne 1 %then %do;
    %put NOTE: >> e33 database part skipped (E33_HAVE_DB=&E33_HAVE_DB.). The WORK reference ran.;
    %return;
  %end;

  /* Explicit: the summary runs in the database; 3 rows come back. */
  proc sql;
    connect to &E33_ENGINE. as db (datasrc="&E33_DSN." authdomain="&E33_AUTHDOMAIN.");
    create table work.e33_db_explicit as
      select * from connection to db (
        select m.plan_cd, count(*) as n_claims, sum(c.paid_amt) as total_paid
          from &E33_SCHEMA..claims c
               join &E33_SCHEMA..members m on c.member_id = m.member_id
          where c.paid_month = date '2025-01-01'
          group by m.plan_cd
      );
    %put NOTE: >> e33 database return code SQLXRC=&sqlxrc.;
    disconnect from db;
  quit;

  /* Implicit: normal PROC SQL on a database LIBNAME, with tracing on. */
  libname DBLIB &E33_ENGINE. datasrc="&E33_DSN." authdomain="&E33_AUTHDOMAIN."
          schema=&E33_SCHEMA.;
  options sastrace=',,,d' sastraceloc=saslog nostsuffix;
  proc sql;
    create table work.e33_db_implicit as
      select m.plan_cd, count(*) as n_claims, sum(c.paid_amt) as total_paid
        from DBLIB.claims as c
             inner join DBLIB.members as m
             on c.member_id = m.member_id
        where c.paid_month = '01JAN2025'd
        group by m.plan_cd;
  quit;
  options sastrace=off;
  libname DBLIB clear;

  /* Parity: the database answer must match the reference. */
  proc sort data=work.e33_db_explicit;
    by plan_cd;
  run;
  proc compare base=work.e33_ref_summary compare=work.e33_db_explicit noprint;
    id plan_cd;
  run;
  %EX_COMPARE_OK(label=e33 database result matches the reference)
%mend e33_db_demo;

%e33_db_demo

/* ==========================================================================
   3. Check it
   ========================================================================== */
title 'e33: reference result (January 2025)';
proc print data=work.e33_ref_summary noobs;
run;
title;

/* January: PPO C1 C2 C5, HMO C3, HDHP C6. C4 and C7 are February. */
%EX_ASSERT_ROWS(ds=work.e33_ref_summary, min=3, max=3, label=e33 reference plans)

/* ==========================================================================
   4. WHAT BREAKS IT (these need a database; read them as a checklist)
   4a. SAS-only syntax inside CONNECTION TO ( ... ): for example
       '01JAN2025'd or a SAS function. The database rejects it, and the log
       shows an ERROR passed back from the database with its own message
       and code. Inside the brackets, write the database's SQL.

   4b. Implicit pass-through with a user-defined format in the WHERE:
         where put(c.plan_cd, $myplan.) = 'GOLD'
       The database knows nothing of $MYPLAN., so SAS cannot pass the
       WHERE down. With SASTRACE on, the SQL sent has no WHERE: every row
       comes back and SAS filters it. Rewrite the WHERE on raw values.

   4c. Join a WORK table to a database table in implicit pass-through:
       the database cannot see WORK, so SAS pulls the database rows and
       joins in SAS. Load the small table to the database first (a
       temporary table), or use DBKEY= for a keyed lookup.

   4d. Credentials typed into the program (user= and password= in the
       LIBNAME or CONNECT). They end up in logs and in version control. Use
       AUTHDOMAIN=, or at least an encoded password from PROC PWENCODE.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e33.md)
   Q1. Explicit or implicit pass-through: what is the difference and when
       do you choose each?
   Q2. How do you find out whether a query ran in the database or in SAS?
   Q3. A job pulls 50 million rows to build a 12-row summary. What do you
       change?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
