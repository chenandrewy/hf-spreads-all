/*
Adapted from iid_to_monthly.sas (chenandrewy/hf-spreads-all).

Original script reads WRDS Intraday Indicators libraries
(libname s_iid "/wrds/nyse/sasdata/wrds_taqs_iid_v1/"; libname ms_iid
"/wrds/nyse/sasdata/wrds_taqms_iid/") and collapses monthly-TAQ (MTAQ)
and millisecond-TAQ (DTAQ) effective/quoted spread series to a single
monthly panel. WRDS access isn't available here, so this bundle
creates a small local library with member datasets named like the
real WRDS_IID tables (wrds_iid_2020, wrds_iid_2020a) so the `set
s_iid.wrds_iid:` / `set ms_iid.wrds_iid_:` colon-prefix reads pick
them up exactly as they would the real tapes. The screening,
last-obs-of-month logic, PROC MEANS collapse, and MTAQ/DTAQ full-join
below are the author's own code, unmodified.
*/

%let s_iid_path = %sysfunc(pathname(work))/s_iid;
%let ms_iid_path = %sysfunc(pathname(work))/ms_iid;
options dlcreatedir;
libname s_iid "&s_iid_path";
libname ms_iid "&ms_iid_path";

/* mock stand-in for s_iid.wrds_iid_2020 (MTAQ, pre-DTAQ style) */
data s_iid.wrds_iid_2020;
	format date date9.;
	informat date date9.;
	input symbol $ date :date9. ESpreadPct_VW1 ESpreadPct_VW0 QSpreadPct_TW_m;
	datalines;
AAA 15JAN2020 0.0021 0.0019 0.0035
AAA 16JAN2020 0.0023 0.0020 0.0033
AAA 31JAN2020 0.0018 0.0017 0.0030
BBB 15JAN2020 0.0041 0.0038 0.0060
BBB 20JAN2020 0.0039 0.0037 0.0058
BBB 31JAN2020 0.0044 0.0040 0.0062
;
run;

/* mock stand-in for ms_iid.wrds_iid_2020a (DTAQ, millisecond) */
data ms_iid.wrds_iid_2020a;
	format date date9.;
	informat date date9.;
	input symbol $ sym_root $ sym_suffix $ date :date9. EffectiveSpread_Percent_DW QuotedSpread_Percent_tw;
	datalines;
CCC CCC . 15JAN2020 0.0012 0.0022
CCC CCC . 16JAN2020 0.0011 0.0021
CCC CCC . 31JAN2020 0.0013 0.0023
DDD DDD . 15JAN2020 0.0027 0.0044
DDD DDD . 28JAN2020 0.0026 0.0042
DDD DDD . 31JAN2020 0.0029 0.0046
;
run;

%let subsamp = not missing(date);

/* ===================== unmodified from here down ===================== */

* ==== IMPORT MTAQ AND COLLAPSE TO MONTHLY ====;

data temp0; set s_iid.wrds_iid:;
	where &subsamp;

	if year(date) < 1999 then espread_pct = 100*ESpreadPct_VW1;
	else espread_pct = 100*ESpreadPct_VW0;
	qspread_pct = 100*QSpreadPct_TW_m; 	* time weighted, market hours;

	yearm = year(date)*100 + month(date);

  	keep date symbol espread_pct qspread_pct yearm;
run;

proc sort data=temp0; by symbol yearm date; run;
data temp1; set temp0;
  	where espread_pct < 4*qspread_pct
		and espread_pct < 40
		and qspread_pct < 40
		and not missing(espread_pct);
  	by symbol yearm;
  	if last.yearm then do;
  		espread_pct_month_end = espread_pct;
	end;
run;

proc means data=temp1 noprint;
	var espread_pct espread_pct_month_end;
	by symbol yearm;
	output out = temp2 mean= /autoname;
run;

data monthly_mtaq; set temp2;
	espread_n = _freq_;
	source = 'mtaq';
	rename espread_pct_month_end_Mean = espread_pct_month_end;
	keep symbol yearm espread: source;
run;

* ==== IMPORT DTAQ AND COLLAPSE TO MONTHLY ====;

data temp0; set ms_iid.wrds_iid_:;
	where &subsamp;

	espread_pct = 100*EffectiveSpread_Percent_DW;
	qspread_pct = 100*QuotedSpread_Percent_tw; 	* time weighted, market hours (only one available);
	yearm = year(date)*100 + month(date);

  	keep date symbol sym_root sym_suffix espread_pct qspread_pct year yearm;
run;

proc sort data=temp0; by symbol yearm date; run;
data temp1; set temp0;
  	where espread_pct < 4*qspread_pct
		and espread_pct < 40
		and qspread_pct < 40
		and not missing(espread_pct);
  	by symbol yearm;
  	if last.yearm then do;
  		espread_pct_month_end = espread_pct;
	end;
run;

proc sort data=temp1; by symbol sym_root sym_suffix yearm; run;
proc means data=temp1 noprint;
	var espread_pct espread_pct_month_end;
	by symbol sym_root sym_suffix yearm;
	output out = temp2 mean= /autoname;
run;

data monthly_dtaq; set temp2;
	espread_n = _freq_;
	source = 'dtaq';
	rename espread_pct_month_end_Mean = espread_pct_month_end;
	keep symbol sym_root sym_suffix yearm espread: source;
run;

* ==== FULL JOIN MTAQ AND DTAQ ==== ;

data temp0; set monthly_mtaq monthly_dtaq;
  symbol = compress(symbol); * clean up a few whitespaces in mtaq;
run;

proc sort data=temp0; by symbol yearm source; run;
data monthly_iid; set temp0;
	by symbol yearm;
	if first.yearm then output;
run;

* ==== SAVE ==== ;
proc print data=monthly_iid (obs=20); run;
