/*
Purpose: Check that %log_message writes a real ERROR or WARNING line, not a NOTE.
Inputs:  src/macros/logging.sas, found through the PROJECT_ROOT environment variable.
Outputs: One line per severity. The log check fails if the two lines declared
         below are missing or written as something else.
Usage:   make sas-run PROGRAMS=tests/test_log_message.sas, on your computer.
         By hand: see tests/test_validate_ds.sas; the steps are the same.
EXPECT-LOG: 1 NOTE [test_log_message] PASS information
EXPECT-LOG: 1 WARNING [test_log_message] a warning
EXPECT-LOG: 1 ERROR [test_log_message] an error
*/
%include "%sysget(PROJECT_ROOT)/src/macros/logging.sas";

%log_message(message=PASS information, severity=INFO, module_name=test_log_message)
%log_message(message=a warning, severity=warn, module_name=test_log_message)
%log_message(message=an error, severity=ERROR, module_name=test_log_message)
