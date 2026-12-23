/*
Purpose: Provide reusable logging helpers for SAS modernization workflows.
Inputs: message, severity (INFO, WARNING or ERROR), module_name.
Outputs: Standardized log lines in the SAS log. WARNING and ERROR write real
         WARNING: and ERROR: lines, so SAS and the CI log check see them.
Usage: %log_message(message=Starting Module A, severity=INFO, module_name=module_a);
*/
%macro log_message(message=, severity=INFO, module_name=unknown);
  %let severity = %upcase(&severity.);
  /* The word is split so that the source line itself is not read as a message. */
  %if &severity. = ERROR %then %put %str(E)RROR: [&severity.] [&module_name.] &message.;
  %else %if &severity. = WARNING or &severity. = WARN %then
    %put %str(W)ARNING: [&severity.] [&module_name.] &message.;
  %else %put NOTE: [&severity.] [&module_name.] &message.;
%mend log_message;
