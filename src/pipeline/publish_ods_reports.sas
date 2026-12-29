/******************************************************************************
 * PROGRAM  : publish_ods_reports.sas
 * PURPOSE  : Practice reports on made-up employees, as an Excel workbook and
 *            a PDF, using PROC REPORT, PROC TABULATE, ODS EXCEL and ODS PDF.
 *            They are not for tax filing.
 *
 * KEY SAS TECHNIQUES DEMONSTRATED:
 *   • ODS EXCEL       — multi-sheet workbook with autofilter, frozen headers,
 *                       and conditional cell shading
 *   • ODS PDF         — styled report with PDF bookmarks/TOC
 *   • PROC REPORT     — columnar report with COMPUTE blocks for dynamic
 *                       row/cell highlighting and summary rows
 *   • PROC TABULATE   — cross-tabulation with nested CLASS variables
 *   • CALL DEFINE()   — runtime cell-level style overrides in PROC REPORT
 *   • RBREAK / BREAK  — report summary rows
 *
 * OUTPUTS : results/reports/ACA_Practice_Report_<YEAR>.xlsx
 *            results/reports/ACA_Practice_Report_<YEAR>.pdf
 *            results/reports/pipeline_audit.log
 * LAYER   : Reporting (output artifacts)
 * DEPENDS : apply_aca_rules_to_gold.sas must have run first.
 ******************************************************************************/

/* PROJECT_ROOT is set by the launcher; pipeline_config.sas stops with an ERROR if it is not. */
%include "%sysget(PROJECT_ROOT)/src/pipeline/pipeline_config.sas";

%let REPORT_DATE_LABEL = %sysfunc(today(), worddate.);
%let EXCEL_FILE = &PROJECT_ROOT./results/reports/ACA_Practice_Report_&G_ACA_REPORTING_YR..xlsx;
%let PDF_FILE   = &PROJECT_ROOT./results/reports/ACA_Practice_Report_&G_ACA_REPORTING_YR..pdf;

%AUDIT_LOG(step=REPORT_STAGE_START, status=START,
           msg=%str(Reporting stage started — generating Excel and PDF outputs));

/* Printed under every table. */
%let PRACTICE_NOTE = Practice data: all employees are made up. Not for tax filing.;
%let WELLNESS_NOTE = Tiers and dollar values are made up. Legal limits on incentives are not tested: the files hold no premiums.;

/* The yearly answer, for the titles below. */
proc sql noprint;
  select put(AVG_FTE_UNITS, 8.2), IS_ALE into :_avg_fte trimmed, :_is_ale trimmed
    from GOLD.ale_determination;
quit;

/* Only a large employer files Form 1095-C; say so wherever the forms are listed. */
%if &_is_ale. = Y %then %do;
  %let FILING_NOTE = Large employer: a Form 1095-C is due for each employee listed.;
%end;
%else %do;
  %let FILING_NOTE = Not a large employer: no Form 1095-C is due. The codes show what a form would say.;
%end;

/* ===========================================================================
   4.1  ODS EXCEL — MULTI-SHEET WORKBOOK
   =========================================================================== */
%AUDIT_LOG(step=REPORT_ODS_EXCEL, status=START, msg=Generating Excel workbook);

ods excel file    = "&EXCEL_FILE."
  options(
    sheet_interval       = 'proc'        /* New proc = new sheet            */
    embedded_titles      = 'yes'
    embedded_footnotes   = 'yes'
    frozen_headers       = 'yes'         /* Freeze header row for scrolling  */
    autofilter           = 'all'         /* Enable column filters in Excel   */
    flow                 = 'tables'
    tab_color            = 'blue'
  );

/* ---------------------------------------------------------------------------
   Sheet 1: Monthly FTE Dashboard
   Shows org-level FTE by month. Whether the org is an Applicable Large
   Employer (ALE) under IRC §4980H depends on the yearly average.
   --------------------------------------------------------------------------- */
ods excel options(sheet_name='Monthly FTE Dashboard' tab_color='cx003087');

title1 j=c height=14pt
  "ACA Employer Mandate — Full-Time Equivalents (FTE) by Month";
title2 j=c height=11pt
  "Reporting Year: &G_ACA_REPORTING_YR. | Generated: &REPORT_DATE_LABEL.";
footnote1 j=l height=8pt "&PRACTICE_NOTE.";
footnote2 j=l height=8pt
  "Average FTE: &_avg_fte. | Large employer (average of 50 or more): &_is_ale.";
footnote3 j=l height=8pt
  "ACA Reference: IRC §4980H | FTE Threshold: &G_FTE_THRESHOLD_HRS. hrs/month";

proc report data=GOLD.org_monthly_fte nowd style(report)=[cellpadding=4];
  columns MONTH_LABEL EMPLOYEE_COUNT FULLTIME_HEADCOUNT TOTAL_FTE_UNITS;

  /* REMEMBER: a summary row is empty under a DISPLAY column. Numbers need an
     ANALYSIS statistic. MEAN, because adding up 12 monthly headcounts counts
     the same people 12 times. */
  define MONTH_LABEL        / order order=data 'Month'
    style(column) = [width=10 just=left];
  define EMPLOYEE_COUNT     / analysis mean 'Total Employees' format=best5.
    style(column) = [just=right];
  define FULLTIME_HEADCOUNT / analysis mean "FT Headcount (≥&G_FTE_THRESHOLD_HRS. hrs)" format=best5.
    style(column) = [just=right];
  define TOTAL_FTE_UNITS    / analysis mean 'Total FTE Units'
    format=8.2 style(column) = [just=right];

  rbreak after / summarize style=[fontweight=bold background=cxE2EFDA];
  /* MONTH_LABEL holds 3 characters, so a longer label would be cut. */
  compute after;
    MONTH_LABEL = 'AVG';
  endcomp;
run;

/* ---------------------------------------------------------------------------
   Sheet 2: 1095-C Offer Code Distribution
   Cross-tab of Line 14 codes by ACA full-time status using PROC TABULATE.
   --------------------------------------------------------------------------- */
ods excel options(sheet_name='1095-C Offer Code Summary' tab_color='cx28A745');

title1 "ACA Form 1095-C — Line 14 Offer Code Distribution";
title2 "Reporting Year: &G_ACA_REPORTING_YR. | All employees | VARIES: the code changes during the year";
footnote1 j=l height=8pt "&PRACTICE_NOTE.";
footnote2 j=l height=8pt
  "Line 14 Reference: IRS Instructions for Forms 1094-C and 1095-C";

proc tabulate data=GOLD.aca_1095c_determination format=comma8.0;
  class  LINE_14_OFFER_CODE LINE_14_DESC ACA_FULLTIME_EMPLOYEE PENALTY_RISK_FLAG;
  var    MONTHS_FULLTIME;

  table
    LINE_14_OFFER_CODE=' ' * LINE_14_DESC=' ',
    N='Employee Count' *
      ACA_FULLTIME_EMPLOYEE='ACA Full-Time?'
    / box    = 'Line 14 Code × Full-Time Status'
      rts    = 60
      indent = 4;

  /* Penalty-risk sub-table */
  table
    PENALTY_RISK_FLAG='At Penalty Risk?',
    N='Employee Count'
    / box = 'Penalty Risk Summary';
run;

/* ---------------------------------------------------------------------------
   Sheet 3: Employee-Level 1095-C Detail
   Employees who are full-time in at least one month. A form is due for them
   only when the employer is large (FORM_1095C_DUE).
   --------------------------------------------------------------------------- */
ods excel options(sheet_name='Employee 1095-C Detail' tab_color='cxFFC107');

title1 "Employee-Level Form 1095-C Detail";
title2 "Reporting Year: &G_ACA_REPORTING_YR. | Full-time in at least one month";
footnote1 j=l height=8pt "&PRACTICE_NOTE.";
footnote2 j=l height=8pt "&FILING_NOTE.";

proc report data=GOLD.aca_1095c_determination (where=(ACA_FULLTIME_EMPLOYEE = 'Y')) nowd;
  columns EMPLOYEE_ID LAST_NAME FIRST_NAME STATE_CD JOB_CLASS EMP_STATUS
          ACA_FULLTIME_EMPLOYEE MONTHS_FULLTIME AVG_MONTHLY_HOURS
          LINE_14_OFFER_CODE LINE_16_SAFE_HBR
          PLAN_CODE COVERAGE_TIER FORM_1095C_DUE PENALTY_RISK_FLAG;

  define EMPLOYEE_ID          / display 'Employee ID'
    style(column)=[width=12 background=cxF8F9FA];
  define LAST_NAME            / display 'Last Name';
  define FIRST_NAME           / display 'First Name';
  define STATE_CD             / display 'State' style(column)=[width=6 just=center];
  define JOB_CLASS            / display 'Job Class';
  define EMP_STATUS           / display 'Status' style(column)=[width=12];
  define ACA_FULLTIME_EMPLOYEE/ display 'ACA FT?' style(column)=[just=center width=8];
  define MONTHS_FULLTIME      / display 'FT Months' style(column)=[just=right];
  define AVG_MONTHLY_HOURS    / display 'Avg Hrs/Mo' format=8.1 style(column)=[just=right];
  define LINE_14_OFFER_CODE   / display 'Line 14'
    style(column)=[just=center width=10 background=cxFFF3CD font_weight=bold];
  define LINE_16_SAFE_HBR     / display 'Line 16'
    style(column)=[just=center width=10];
  define PLAN_CODE            / display 'Plan Code';
  define COVERAGE_TIER        / display 'Coverage Tier';
  define FORM_1095C_DUE       / display 'Form Due?' style(column)=[just=center width=10];
  define PENALTY_RISK_FLAG    / display 'Penalty Risk?'
    style(column)=[just=center width=12];

  /* Highlight employees with potential §4980H penalty exposure */
  compute PENALTY_RISK_FLAG;
    if PENALTY_RISK_FLAG = 'Y' then
      call define(_row_, 'style', 'style=[background=cxFFE5E5]');
  endcomp;
run;

/* ---------------------------------------------------------------------------
   Sheet 4: Wellness Incentive Summary
   Points and made-up incentive values per tier.
   --------------------------------------------------------------------------- */
ods excel options(sheet_name='Wellness Incentive Summary' tab_color='cx6F42C1');

title1 "Employee Wellness Program — Tier Summary";
title2 "Reporting Year: &G_ACA_REPORTING_YR. | Max Annual Points: &G_WELLNESS_MAX_PTS.";
footnote1 j=l height=8pt "&PRACTICE_NOTE.";
footnote2 j=l height=8pt "&WELLNESS_NOTE.";

proc report data=GOLD.wellness_incentive_summary nowd;
  columns INCENTIVE_TIER N
          TOTAL_RAW_PTS TOTAL_CAPPED_PTS INCENTIVE_VALUE_USD TOTAL_EVENTS;

  define INCENTIVE_TIER        / group 'Incentive Tier'
    style(column)=[font_weight=bold];
  define N                     / 'Employee Count' format=comma8.0;
  define TOTAL_RAW_PTS         / analysis mean 'Avg Raw Points' format=8.1;
  define TOTAL_CAPPED_PTS      / analysis mean 'Avg Capped Points' format=8.1;
  define INCENTIVE_VALUE_USD   / analysis mean 'Avg Incentive ($)' format=dollar8.0;
  define TOTAL_EVENTS          / analysis sum  'Total Activity Events' format=comma10.0;

  /* Color-code tiers */
  compute INCENTIVE_TIER;
    /* _BREAK_ is blank on ordinary rows, so the summary row keeps its own color. */
    if missing(_break_) then select (INCENTIVE_TIER);
      when ('PLATINUM') call define(_col_, 'style', 'style=[background=cxE0E0E0]');
      when ('GOLD')     call define(_col_, 'style', 'style=[background=cxFFF3CD]');
      when ('SILVER')   call define(_col_, 'style', 'style=[background=cxF8F9FA]');
      otherwise         call define(_col_, 'style', 'style=[background=cxCD7F32 color=white]');
    end;
  endcomp;

  rbreak after / summarize style=[fontweight=bold background=cxE2EFDA];
  compute after;
    INCENTIVE_TIER = 'ALL';
  endcomp;
run;

ods excel close;

%AUDIT_LOG(step=REPORT_ODS_EXCEL, status=SUCCESS,
           msg=%str(Excel workbook written to &EXCEL_FILE.));

/* ===========================================================================
   4.2  ODS PDF — PRACTICE REPORT WITH BOOKMARKS
   =========================================================================== */
%AUDIT_LOG(step=REPORT_ODS_PDF, status=START, msg=Generating PDF report);

options nodate nonumber;

ods pdf file    = "&PDF_FILE."
        style   = Journal2
        pdftoc  = 3              /* Table of contents nesting depth   */
        bookmarkgen = yes        /* Generate PDF bookmark panel        */
        notoc;                   /* TOC is auto-generated by bookmarks */

/* PDF Cover Page. ^{style ...} needs ^ declared as the escape character. */
ods escapechar='^';
ods pdf text =
  "^{style[fontsize=20pt fontweight=bold just=c]ACA Employer Shared Responsibility}";
ods pdf text =
  "^{style[fontsize=20pt fontweight=bold just=c]Practice Report}";
ods pdf text = " ";
ods pdf text =
  "^{style[fontsize=12pt just=c]Reporting Year: &G_ACA_REPORTING_YR.}";
ods pdf text =
  "^{style[fontsize=10pt just=c color=gray]Generated: &REPORT_DATE_LABEL.}";
ods pdf text = " ";
ods pdf text =
  "^{style[fontsize=9pt just=c color=darkred fontweight=bold]&PRACTICE_NOTE.}";
ods pdf text = " ";
ods pdf text =
  "^{style[fontsize=8pt just=c color=gray]Simplified rules of IRC §4980H. docs/ACA_RULES.md lists the limits.}";

/* -------- Section 1: ALE Determination ---------------------------------- */
ods proclabel "Section 1: ALE Determination";

/* Titles and footnotes carry over between procedures: clear the wellness note
   left by the last Excel sheet. */
footnote1 j=l height=8pt "&PRACTICE_NOTE.";
footnote2;
title1 height=14pt "Section 1: Applicable Large Employer (ALE) Determination";
title2 height=10pt
  "Average FTE of the 12 months: &_avg_fte. | ALE (average of 50 or more): &_is_ale.";

proc report data=GOLD.org_monthly_fte nowd
  style(report) = [rules=all frame=box]
  style(header) = [background=cx003087 color=white fontweight=bold just=center];

  columns MONTH_LABEL EMPLOYEE_COUNT FULLTIME_HEADCOUNT TOTAL_FTE_UNITS;

  define MONTH_LABEL        / order order=data 'Reporting Month';
  define EMPLOYEE_COUNT     / analysis mean 'Total Employees' format=best5.;
  define FULLTIME_HEADCOUNT / analysis mean 'Full-Time Headcount' format=best5.;
  define TOTAL_FTE_UNITS    / analysis mean 'FTE Units (IRC §4980H)' format=8.2;

  rbreak after / summarize
    style=[fontweight=bold background=cxE2EFDA];

  /* MONTH_LABEL holds 3 characters, so a longer label would be cut. */
  compute after;
    MONTH_LABEL = 'AVG';
  endcomp;
run;

/* -------- Section 2: 1095-C Filing Statistics --------------------------- */
ods proclabel "Section 2: Form 1095-C Statistics";

title1 height=14pt "Section 2: Form 1095-C — Offer of Coverage Statistics";
title2 height=10pt
  "Employees who are full-time in at least one month. VARIES: the code changes during the year.";
footnote2 j=l height=8pt "&FILING_NOTE.";

proc report data=GOLD.aca_1095c_determination (where=(ACA_FULLTIME_EMPLOYEE = 'Y')) nowd
  style(report) = [rules=all frame=box]
  style(header) = [background=cx003087 color=white fontweight=bold just=center];

  columns LINE_14_OFFER_CODE LINE_14_DESC N MONTHS_FULLTIME;

  define LINE_14_OFFER_CODE / group   'Line 14 Code'
    style(column)=[just=center font_weight=bold width=12];
  define LINE_14_DESC       / group   'Offer of Coverage Description';
  define N                  / 'Employee Count'     format=comma8.0;
  define MONTHS_FULLTIME    / analysis mean 'Avg FT Months' format=8.1;

  rbreak after / summarize
    style=[fontweight=bold background=cxE2EFDA];
run;

/* -------- Section 3: Penalty Risk Summary ------------------------------- */
ods proclabel "Section 3: IRC §4980H Penalty Risk";

title1 height=14pt "Section 3: §4980H(b) Employer Penalty Risk Assessment";
title2 height=10pt
  "Exposed: full-time in a month and no line 16 code. At risk: exposed, and a large employer.";

/* The list below prints nothing when nobody is at risk, so show the counts first. */
proc sql;
  create table work.penalty_summary as
  select "&_is_ale." as IS_ALE length=1,
         sum(MONTHS_EXPOSED > 0)      as N_EXPOSED,
         sum(PENALTY_RISK_FLAG = 'Y') as N_AT_RISK
  from GOLD.aca_1095c_determination;
quit;

proc report data=work.penalty_summary nowd
  style(report) = [rules=all frame=box]
  style(header) = [background=cx003087 color=white fontweight=bold just=center];

  columns IS_ALE N_EXPOSED N_AT_RISK;

  define IS_ALE    / display 'Large Employer?' style(column)=[just=center];
  define N_EXPOSED / display 'Employees Exposed';
  define N_AT_RISK / display 'Employees at Penalty Risk';
run;

proc report data=GOLD.aca_1095c_determination (where=(PENALTY_RISK_FLAG='Y')) nowd
  style(report) = [rules=all frame=box]
  style(header) = [background=cx721C24 color=white fontweight=bold just=center];

  columns EMPLOYEE_ID LAST_NAME FIRST_NAME STATE_CD JOB_CLASS
          MONTHS_FULLTIME LINE_14_OFFER_CODE LINE_16_SAFE_HBR;

  define EMPLOYEE_ID         / display 'Employee ID';
  define LAST_NAME           / display 'Last Name';
  define FIRST_NAME          / display 'First Name';
  define STATE_CD            / display 'State' style(column)=[just=center];
  define JOB_CLASS           / display 'Job Class';
  define MONTHS_FULLTIME     / display 'FT Months' style(column)=[just=right];
  define LINE_14_OFFER_CODE  / display 'Line 14'
    style(column)=[just=center font_weight=bold background=cxFFE5E5];
  define LINE_16_SAFE_HBR    / display 'Line 16' style(column)=[just=center];
run;

/* -------- Section 4: Wellness Program ----------------------------------- */
ods proclabel "Section 4: Wellness Program";

title1 height=14pt "Section 4: Wellness Program — Tier Summary";
title2;
footnote2 j=l height=8pt "&WELLNESS_NOTE.";

proc report data=GOLD.wellness_incentive_summary nowd
  style(report) = [rules=all frame=box]
  style(header) = [background=cx003087 color=white fontweight=bold just=center];

  columns INCENTIVE_TIER N TOTAL_CAPPED_PTS INCENTIVE_VALUE_USD;

  define INCENTIVE_TIER       / group 'Incentive Tier' style(column)=[font_weight=bold];
  define N                    / 'Employees' format=comma8.0;
  define TOTAL_CAPPED_PTS     / analysis mean 'Avg Points (Capped)' format=8.1;
  define INCENTIVE_VALUE_USD  / analysis sum  'Total Incentive Value ($)' format=dollar10.0;

  rbreak after / summarize style=[fontweight=bold background=cxE2EFDA];
  compute after;
    INCENTIVE_TIER = 'ALL';
  endcomp;
run;

ods pdf close;

title;
footnote;
options date number;

%validate_no_errors(label=Report stage)

%AUDIT_LOG(step=REPORT_ODS_PDF, status=SUCCESS,
           msg=%str(PDF report written to &PDF_FILE.));

%AUDIT_LOG(step=REPORT_STAGE_COMPLETE, status=SUCCESS,
           msg=%str(*** FULL PIPELINE COMPLETE — Run ID: &G_PIPELINE_RUN_ID. ***));

%put NOTE: *** PIPELINE COMPLETE — All pipeline programs executed successfully ***;
%put NOTE: *** Run ID: &G_PIPELINE_RUN_ID. | Date: &G_PIPELINE_RUN_DT. ***;
%put NOTE: *** Excel: &EXCEL_FILE. ***;
%put NOTE: *** PDF:   &PDF_FILE. ***;
