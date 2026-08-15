/*
Adapted from combine_and_average.sas (chenandrewy/hf-spreads-all).

Original script points a libname at a WRDS-server output directory
holding many annual spread_issm_* datasets (libname many
"~/temp_output/"), auto-discovers their names with PROC CONTENTS,
appends them all into one dataset, aggregates daily spreads to
monthly with PROC SQL, and exports both to CSV. That directory only
exists after issm_spreads.sas has run for every exchange/year on the
WRDS server. Here the libname points at a small local directory
holding a few spread_issm_* member datasets shaped like real output
(symbol/date/effectivespread_percent_ave/_dw/_sw), and the two CSV
export paths are redirected to the bundle's own input/ directory. The
auto-discovery macro, the append loop, the monthly SQL aggregation,
and the exports below are the author's own code, unmodified.
*/

libname many "%sysfunc(pathname(work))/many";
options dlcreatedir;

/* mock stand-in for many.spread_issm_nyam2018 */
data many.spread_issm_nyam2018;
	length symbol $8;
	format date date9.;
	informat date date9.;
	input symbol $ date :date9. sumdollar sumsize
	      effectivespread_dollar_ave effectivespread_percent_ave
	      effectivespread_dollar_dw effectivespread_dollar_sw
	      effectivespread_percent_dw effectivespread_percent_sw;
	datalines;
AAA 15JAN2018 7527.5 750 0.03 0.0030 0.0247 0.0247 0.0025 0.0025
AAA 16JAN2018 8012.0 800 0.028 0.0028 0.0231 0.0232 0.0023 0.0023
BBB 15JAN2018 15062.5 750 0.045 0.0022 0.0500 0.0500 0.0025 0.0025
;
run;

/* mock stand-in for many.spread_issm_nasd2018 */
data many.spread_issm_nasd2018;
	length symbol $8;
	format date date9.;
	informat date date9.;
	input symbol $ date :date9. sumdollar sumsize
	      effectivespread_dollar_ave effectivespread_percent_ave
	      effectivespread_dollar_dw effectivespread_dollar_sw
	      effectivespread_percent_dw effectivespread_percent_sw;
	datalines;
CCC 15JAN2018 4210.0 500 0.019 0.0018 0.0150 0.0151 0.0014 0.0014
DDD 20JAN2018 5320.5 620 0.021 0.0020 0.0175 0.0176 0.0016 0.0016
;
run;

%let goodyear = 2018;

%let dailyname   = "%sysfunc(pathname(work))/issm_daily.csv";
%let monthlyname = "%sysfunc(pathname(work))/issm_monthly.csv";

/* ===================== unmodified from here down ===================== */

proc contents data = many._all_ noprint out = contents (keep = memname);
run;

proc sort data = contents nodupkey;
  by memname;
run;

data _null_;
  set contents end = last;
  by memname;
  i + 1;

  call symputx('name'||trim(left(put(i,8.))),memname);
  if last then call symputx('count',i);

run;

data final; set many.spread_issm_nyam&goodyear;
	where symbol = "00";
run;

%macro combine;
  %do i = 1 %to &count;
  proc append base = final data = many.&&name&i force;
    run;
  %end;
%mend combine;

%combine;

 proc sql noprint; create table monthly
	as
     select distinct symbol,
	     year(date)      as year,
	     month(date)     as month,
		 count(effectivespread_percent_ave) as eff_spread_n,
	     avg(effectivespread_percent_ave) as eff_spread_ave,
	     avg(effectivespread_percent_dw) as eff_spread_dw_ave,
	     avg(effectivespread_percent_sw) as eff_spread_sw_ave
     from final
     group by symbol, year, month;
 quit;


proc print data = monthly (obs = 500); run;

proc export data = final
  outfile = &dailyname
  dbms = csv
  replace;
run;

proc export data = monthly
  outfile = &monthlyname
  dbms = csv
  replace;
run;
