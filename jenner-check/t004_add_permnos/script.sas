/*
Adapted from add_permnos.sas (chenandrewy/hf-spreads-all).

Original script imports issm_monthly.csv and wrds_iid_monthly.csv
(the outputs of combine_and_average.sas and iid_to_monthly.sas,
running on the WRDS server), pulls crsp.msenames, appends ISSM+IID
into hf0, and left-joins permnos onto hf0 by ticker+shrcls+date-range
(the hf1 step) before a second pass using WRDS's %TCLINK algorithm
(the hf2 step, not included in this bundle). Here the two CSV imports
are replaced with small inline datasets shaped like the real monthly
exports, and crsp.msenames is replaced with a handful of mock
security-name records. The symbol-splitting, msenames date-range
prep, and the ticker+shrcls permno join below are the author's own
code, unmodified.
*/

libname crsp "%sysfunc(pathname(work))/crsp";
options dlcreatedir;

/* mock stand-in for crsp.msenames. shrcls is blank for ordinary common
   shares (matches sym_suffix='' produced below for plain tickers with
   no ISSM suffix -- see scan()/cats() logic downstream) */
data crsp.msenames;
	length ticker $8 shrcls $1;
	format namedt nameendt date9.;
	informat namedt nameendt date9.;
	input permno ticker $ namedt :date9. nameendt :date9.;
	shrcls = '';
	datalines;
10001 AAA 01JAN2018 31DEC2020
10002 BBB 01JAN2018 31DEC2020
10003 CCC 01JAN2018 31DEC2020
10004 DDD 01JAN2018 31DEC2020
;
run;

/* mock stand-in for the proc import of ~/temp_output/issm_monthly.csv
   (shaped like combine_and_average.sas's monthly export) */
data issm;
	length symbol $8;
	input symbol $ year month eff_spread_n eff_spread_ave eff_spread_dw_ave eff_spread_sw_ave;
	datalines;
AAA 2018 1 2 0.0029 0.0024 0.0024
BBB 2018 1 1 0.0022 0.0025 0.0025
;
run;

/* mock stand-in for the proc import of ~/temp_output/wrds_iid_monthly.csv
   (shaped like iid_to_monthly.sas's monthly export) */
data iid;
	length symbol $8 sym_root $8 sym_suffix $8 source $4;
	input symbol $ sym_root $ yearm espread_pct_Mean espread_pct_month_end espread_n source $;
	sym_suffix = '';
	datalines;
CCC CCC 201801 0.12 0.13 3 dtaq
DDD DDD 201801 0.27 0.29 3 dtaq
;
run;

/* ===================== unmodified from here down ===================== */

data msenames; set crsp.msenames;
	* round to nearest month to ensure distinct;
	* note this means we should use < for end dates;
	linkstart = namedt; linkend = nameendt;
	if day(linkstart) > 15 then linkstart = intnx('month', linkstart, 1);
	if day(linkend) > 15 then linkend = intnx('month', linkend, 1);

	linkyearmstart = year(linkstart)*100 + month(linkstart);
	linkyearmend = year(linkend)*100 + month(linkend);

	keep permno namedt nameendt ticker shrcls link: name:;
run;

data temp; set issm;
	sym_root = scan(symbol,1,'.');
	suffix_1 = scan(symbol,2,'.');
	suffix_2 = scan(symbol,3,'.');
	sym_suffix = cats(suffix_1,suffix_2); * ISSM has double suffixes, like .A.WI.  We turn this into .AWI;

	espread_pct_mean = eff_spread_dw_ave*100;
	yearm = year*100 + month;
	espread_n = eff_spread_n;
	espread_pct_month_end = .;

	keep sym_root sym_suffix espread: symbol yearm;
run;

data hf0;
	set temp iid;
run;

proc sql; create table hf1 as select
	a.*, b.permno
	from hf0 as a
	left join msenames as b
	on a.sym_root = b.ticker and a.sym_suffix = b.shrcls
	and a.yearm >= b.linkyearmstart and a.yearm < b.linkyearmend
	and not missing(a.sym_root);
quit;

data hf1; format permno yearm _all_;  set hf1; run;

proc print data=hf1; run;
