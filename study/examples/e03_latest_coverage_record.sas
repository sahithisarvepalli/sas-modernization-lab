/* EXAMPLE  : e03 - Latest coverage record per member (LAST. vs NODUPKEY vs NODUPRECS)
 * SCENARIO : Practice scenario on synthetic data. A benefits feed sends
 *            several coverage rows per member, including resends and
 *            same-day corrections. Downstream needs only the latest row.
 * TOPIC    : PROC SORT + LAST., NODUPKEY with DUPOUT=, NODUPRECS and why it
 *            can miss duplicates, deterministic tie-breaks
 * JD SKILL : SAS Base data manipulation
 * SOURCES  : Base SAS Procedures Guide, PROC SORT (NODUPKEY, NODUPRECS,
 *            DUPOUT=, EQUALS) and SORTDUP= system option, documentation.sas.com.
 * REVISION : study/revision/02_by_group_processing.md
 *
 * Purpose: Pick one latest row per member two ways and prove they agree;
 *          show where NODUPRECS leaves duplicates behind.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E03_COV_RAW, WORK.E03_LATEST_A, WORK.E03_LATEST_B,
 *          WORK.E03_DROPPED_B, WORK.E03_DR_BY_KEY, WORK.E03_DR_BY_ALL.
 * Usage:   %let PROJECT_ROOT = ~/sas-modernization-lab;   (once per session)
 *          %include "&PROJECT_ROOT./study/examples/e03_latest_coverage_record.sas";
 *
 * EXPECTED LOG: no ERROR, no WARNING. PROC SORT NOTEs about deleted
 *          duplicate observations are expected.
 */

%include "&PROJECT_ROOT./study/examples/_setup.sas";

/* ==========================================================================
   1. Make the input
   rec_seq is the row's position in the feed; later rows are newer sends.
   Bad rows on purpose: a missing member_id, exact resends of one row (M300),
   and a same-day correction (M200 has two rows starting 2025-01-01).
   ========================================================================== */
data work.e03_cov_raw;
  infile datalines dsd truncover;
  input rec_seq member_id :$5. cov_start :yymmdd10. plan_cd :$4. tier :$3.;
  format cov_start yymmdd10.;
datalines;
1,M100,2024-01-01,PPO,EE
2,M100,2025-01-01,HMO,EE
3,M200,2025-01-01,PPO,FAM
4,M300,2024-07-01,HDHP,ES
5,M200,2025-01-01,HMO,FAM
6,M300,2024-07-01,HDHP,ES
7,,2025-01-01,PPO,EE
8,M400,2025-03-01,PPO,EC
9,M300,2025-01-01,HMO,ES
10,M300,2024-07-01,HDHP,ES
;
run;

%EX_ASSERT_ROWS(ds=work.e03_cov_raw, min=10, max=10, label=e03 raw feed)

/* ==========================================================================
   2. The technique
   2a. Way A: sort ascending, keep LAST.
   rec_seq is the tie-break. Without it, which of M200's two 2025-01-01
   rows is "latest" depends on feed order (see WHAT BREAKS IT).
   ========================================================================== */
proc sort data=work.e03_cov_raw out=work.e03_sorted_a;
  where not missing(member_id);
  by member_id cov_start rec_seq;
run;

data work.e03_latest_a;
  set work.e03_sorted_a;
  by member_id;
  if last.member_id;
run;

/* --------------------------------------------------------------------------
   2b. Way B: sort descending, then NODUPKEY keeps the first row per key.
   That relies on EQUALS (the default): rows with the same member_id keep
   their order from the first sort. DUPOUT= keeps what was dropped, so the
   choice can be audited.
   -------------------------------------------------------------------------- */
proc sort data=work.e03_cov_raw out=work.e03_sorted_b;
  where not missing(member_id);
  by member_id descending cov_start descending rec_seq;
run;

proc sort data=work.e03_sorted_b out=work.e03_latest_b
          nodupkey dupout=work.e03_dropped_b;
  by member_id;
run;

/* --------------------------------------------------------------------------
   2c. NODUPRECS removes a row only if it equals the row just written out.
   Make a copy without rec_seq first, otherwise no two rows are equal.
   Do not use DROP= on the DATA= side of PROC SORT for this: with the default
   SORTDUP=PHYSICAL, NODUPRECS still compares the dropped columns.
   -------------------------------------------------------------------------- */
data work.e03_cov_norec;
  set work.e03_cov_raw(drop=rec_seq);
run;

/* Sorted by member_id only, M300's rows stay in feed order:
   2024-07 HDHP, 2024-07 HDHP, 2025-01 HMO, 2024-07 HDHP.
   The second row matches the first and goes; the fourth does not match the
   third, so it stays even though it is a duplicate. */
proc sort data=work.e03_cov_norec out=work.e03_dr_by_key noduprecs;
  by member_id;
run;

/* Sorted by every column, identical rows sit next to each other. */
proc sort data=work.e03_cov_norec out=work.e03_dr_by_all noduprecs;
  by _all_;
run;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e03: latest coverage per member (Way A)';
proc print data=work.e03_latest_a noobs;
run;

title 'e03: rows NODUPKEY dropped (Way B audit trail)';
proc print data=work.e03_dropped_b noobs;
run;

title 'e03: NODUPRECS by member_id only - M300 still has a duplicate';
proc print data=work.e03_dr_by_key noobs;
  where member_id = 'M300';
run;
title;

/* Expected latest rows: M100 rec 2, M200 rec 5, M300 rec 9, M400 rec 8. */
%EX_ASSERT_ROWS(ds=work.e03_latest_a,  min=4, max=4, label=e03 Way A one row per member)
%EX_ASSERT_ROWS(ds=work.e03_latest_b,  min=4, max=4, label=e03 Way B one row per member)
%EX_ASSERT_ROWS(ds=work.e03_dropped_b, min=5, max=5, label=e03 Way B dropped rows)

/* Way B comes out in member_id order too, so an ID compare works. */
proc compare base=work.e03_latest_a compare=work.e03_latest_b;
  id member_id;
run;
%EX_COMPARE_OK(label=e03 Way A vs Way B)

/* 10 rows: NODUPRECS by key removes 1, by all columns removes 2. */
%EX_ASSERT_ROWS(ds=work.e03_dr_by_key, min=9, max=9, label=e03 NODUPRECS by member_id)
%EX_ASSERT_ROWS(ds=work.e03_dr_by_all, min=8, max=8, label=e03 NODUPRECS by _ALL_)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) LAST. with no BY statement:

     data work.e03_broken_a;
       set work.e03_sorted_a;
       if last.member_id;
     run;

   Log: NOTE: Variable 'last.member_id'n is uninitialized.
   Output: 0 rows, because the flag is missing and the IF is never true.

   (b) No tie-break. Drop rec_seq from both sorts:
         Way A:  by member_id cov_start;              then LAST.
         Way B:  by member_id descending cov_start;   then NODUPKEY
   Log: clean. But for M200 Way A keeps rec 5 (HMO) and Way B keeps rec 3
   (PPO), because EQUALS keeps tied rows in feed order and the two ways read
   that order from opposite ends. PROC COMPARE shows plan_cd unequal for M200.
   ========================================================================== */

/* ==========================================================================
   5. INTERVIEW (answers in answers/e03.md)
   Q1. Why can NODUPRECS leave duplicate rows in the output? How do you make
       it reliable, and what does SORTDUP= have to do with it?
   Q2. Two rows for the same member have the same cov_start. How do you
       decide which is latest, and how do you make the choice repeatable?
   Q3. NODUPKEY and IF LAST. both give one row per key. When would you pick
       each, and how do you see what NODUPKEY threw away?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
