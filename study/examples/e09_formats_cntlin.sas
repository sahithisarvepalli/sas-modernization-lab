/* EXAMPLE  : e09 - Plan codes to descriptions and age bands
 * SCENARIO : Practice scenario on synthetic data. An enrollment file holds
 *            plan codes, coverage tiers and ages. Reports need plan names
 *            from a reference table, age bands, and a numeric tier code.
 * TOPIC    : PROC FORMAT VALUE and INVALUE, CNTLIN= formats from a table
 *            (with an OTHER row), PUT vs INPUT
 * JD SKILL : SAS Base data manipulation; workflow automation (data-driven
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
 * Usage:   %let PROJECT_ROOT = ~/sas-modernization-lab;   (once per session)
 *          %include "&PROJECT_ROOT./study/examples/e09_formats_cntlin.sas";
 *
 * EXPECTED LOG: no ERROR, no WARNING. A PROC SORT NOTE about one deleted
 *          duplicate observation is expected.
 */

%include "&PROJECT_ROOT./study/examples/_setup.sas";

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
   5. INTERVIEW (answers in answers/e09.md)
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
