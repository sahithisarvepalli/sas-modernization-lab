/*
Purpose: Pack every saved .log in the repo's SAS folders into one zip in your
         SAS OnDemand home folder, so you download one file instead of one log
         at a time. Steps: docs/SAS_ONDEMAND.md.
Inputs:  The repo in LAB_DIR (put there by _get_repo.sas), with logs written
         by _save_logs.sas. FOLDERS lists the repo folders to pack.
Outputs: ~/sas-lab-logs.zip. Each log keeps its folder inside the zip, so
         unzipping it at the top of your clone puts every log beside its
         program.
Usage:   Submit after _save_logs.sas. Download sas-lab-logs.zip from your home
         folder (right click, Download), then in your clone run
           unzip -o ~/Downloads/sas-lab-logs.zip
         and commit the logs with their programs.
*/
%let LAB_DIR = %sysget(HOME)/sas-modernization-lab;
%let FOLDERS = study/examples tests/sas;
%let ZIP_DIR = %sysget(HOME);

%macro zip_logs(folders=&FOLDERS.);
  %local i folder fref rc did j name count;
  %let count = 0;
  ods package(logs) open nopf;
  %do i = 1 %to %sysfunc(countw(&folders., %str( )));
    %let folder = %scan(&folders., &i., %str( ));
    %let fref = zipdir;
    %let rc = %sysfunc(filename(fref, &LAB_DIR./&folder.));
    %let did = %sysfunc(dopen(&fref.));
    %if &did. = 0 %then %put NOTE: [zip_logs] Skipped &folder.: no such folder.;
    %else %do;
      %do j = 1 %to %sysfunc(dnum(&did.));
        %let name = %sysfunc(dread(&did., &j.));
        %if %sysfunc(prxmatch(/\.log$/, &name.)) %then %do;
          ods package(logs) add file="&LAB_DIR./&folder./&name." path="&folder./";
          %let count = %eval(&count. + 1);
        %end;
      %end;
      %let rc = %sysfunc(dclose(&did.));
    %end;
    %let rc = %sysfunc(filename(fref));
  %end;
  ods package(logs) publish archive
    properties(archive_name="sas-lab-logs.zip" archive_path="&ZIP_DIR.");
  ods package(logs) close;
  %put NOTE: [zip_logs] DONE. &count. log(s) in &ZIP_DIR./sas-lab-logs.zip.;
%mend zip_logs;

%zip_logs()
