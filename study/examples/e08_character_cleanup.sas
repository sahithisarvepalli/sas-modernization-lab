/* EXAMPLE  : e08 - Character cleanup of names and IDs
 * SCENARIO : Practice scenario on synthetic data. A member roster arrives
 *            with IDs typed by hand (spaces, hyphens, lower case) and names
 *            with stray blanks, tabs and mixed case. Standardise them and
 *            validate the ID pattern: two letters then seven digits.
 * TOPIC    : STRIP, COMPBL, COMPRESS with modifiers, PRXMATCH, PROPCASE,
 *            CATX, LENGTH of character results
 * JD SKILL : SAS Base data manipulation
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
 * Usage:   %let PROJECT_ROOT = ~/sas-modernization-lab;   (once per session)
 *          %include "&PROJECT_ROOT./study/examples/e08_character_cleanup.sas";
 *
 * EXPECTED LOG: no ERROR, no WARNING; PASS lines from the checks.
 */

%include "&PROJECT_ROOT./study/examples/_setup.sas";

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
  length id_clean $14 first_clean last_clean $20 full_name $42;

  /* COMPRESS with no characters to remove and modifiers 'kad' means KEEP
     only alphabetic and digit characters: blanks and hyphens go. */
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
   5. INTERVIEW (answers in answers/e08.md)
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
