/*
Purpose: Bootstrap advanced SAS core patterns for shared module A examples.
Inputs: Source data assigned by the calling environment.
Outputs: Logged execution flow and placeholder transformed datasets.
Usage: %include "%sysget(PROJECT_ROOT)/src/modules/module_a_advanced_core/main.sas";
*/
%include "%sysget(PROJECT_ROOT)/src/macros/logging.sas";
%include "%sysget(PROJECT_ROOT)/src/macros/validation.sas";

%log_message(message=Module A bootstrap started, severity=INFO, module_name=module_a_advanced_core);
%put NOTE: Add PROC SQL optimization and macro framework examples here.;
