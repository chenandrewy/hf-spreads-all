/*
Adapted from issm_spreads.sas (chenandrewy/hf-spreads-all).

Original script reads ISSM quote/trade tapes from a WRDS server library
(libname issm '/wrds/issm/sasdata') selected by two command-line macro
variables (&yyyy, &exchprefix) and writes a permno-day effective-spread
dataset to ~/temp_output/. WRDS access isn't available here, so this
bundle replaces the two libname-based `set issm.&exchprefix._qt&yyyy` /
`set issm.&exchprefix._tr&yyyy` reads with small inline quote and trade
tables shaped like real ISSM records (mode/oexch/bid/ofr/size fields,
NYSE ticker symbols, one trading day). Every filter, the NBBO array
logic, the Lee-Ready/EMO/CLNV trade-classification steps, and the
dollar/share-weighted effective-spread aggregation below are the
author's own code, unmodified.
*/

%let yyyy = 2020;
%let exchprefix = nyam;
%let quotedelay = 2;

%let _timer_start = %sysfunc(datetime());

%let sample = date > -99999;

/* mock stand-in for issm.&exchprefix._qt&yyyy */
data quote0;
	format date date9. time time.;
	informat date date9.;
	input symbol $ date :date9. time :time. oexch $ mode $ bid ofr bidsize ofrsize;
	datalines;
AAA 15JAN2020 09:30:05 N . 10.00 10.05 5 5
AAA 15JAN2020 09:31:10 N . 10.01 10.06 3 4
AAA 15JAN2020 09:45:00 T . 10.02 10.09 2 2
AAA 15JAN2020 10:15:00 N . 10.03 10.04 6 6
AAA 15JAN2020 11:00:00 N . 10.50 3.00 4 4
AAA 15JAN2020 13:00:00 N . 9.98 10.03 5 5
AAA 15JAN2020 15:59:00 N . 10.10 10.15 7 7
BBB 15JAN2020 09:30:00 N . 20.00 20.10 5 5
BBB 15JAN2020 10:00:00 T . 20.05 20.12 4 4
BBB 15JAN2020 14:30:00 N . 20.20 20.25 6 6
;
run;
data quote; set quote0; run;

/* mock stand-in for issm.&exchprefix._tr&yyyy */
data trade0;
	format date date9. time time.;
	informat date date9.;
	input symbol $ date :date9. time :time. cond $ price size;
	datalines;
AAA 15JAN2020 09:31:20 00 10.05 100
AAA 15JAN2020 09:46:00 00 10.06 200
AAA 15JAN2020 10:16:00 00 10.035 300
AAA 15JAN2020 13:05:00 00 10.00 150
AAA 15JAN2020 15:59:30 00 10.12 400
BBB 15JAN2020 09:35:00 00 20.08 500
BBB 15JAN2020 10:05:00 00 20.09 250
BBB 15JAN2020 14:35:00 00 20.22 120
;
run;
data trade; set trade0; type='T'; run;

/* ===================== unmodified from here down ===================== */

/* STEP 5: NATIONAL BEST BID AND OFFER (NBB0) CALCULATION */

proc sort data=quote;
	by oexch; * new;
run;

data quote;
    set quote;
    retain ExchangeID;
    if _N_=1 then ExchangeID=0;
    if first.oexch then ExchangeID=ExchangeID+1;
    by oexch;
run;

data _null_;
 	set quote end=eof;
 	retain MaxExchangeID;
 	if ExchangeID gt MaxExchangeID then MaxExchangeID=ExchangeID;
 	if eof then call symput('MaxExchangeID',MaxExchangeID);
run;

%put &MaxExchangeID;
proc sort data=quote;
	by symbol date time;
run;

%macro BBO;
data quote;
    set quote;
	by symbol date;
	array exbid(&MaxExchangeID);exbid(ExchangeID)=bid;
	array exofr(&MaxExchangeID);exofr(ExchangeID)=ofr;
	array exbidsz(&MaxExchangeID);exbidsz(ExchangeID)=bidsize*100;
	array exofrsz(&MaxExchangeID);exofrsz(ExchangeID)=ofrsize*100;
%do i=1 %to &MaxExchangeID;
	retain exbidR&i exofrR&i exbidszR&i exofrszR&i;
	if first.symbol or first.date then exbidR&i=exbid&i;
    if exbid&i ge 0 then exbidR&i=exbid&i;
        else exbidR&i=exbidR&i+0;
	if first.symbol or first.date then exofrR&i=exofr&i;
    if exofr&i ge 0 then exofrR&i=exofr&i;
        else exofrR&i=exofrR&i+0;
	if first.symbol or first.date then exbidszR&i=exbidsz&i;
    if exbidsz&i ge 0 then exbidszR&i=exbidsz&i;
        else exbidszR&i=exbidszR&i+0;
	if first.symbol or first.date then exofrszR&i=exofrsz&i;
    if exofrsz&i ge 0 then exofrszR&i=exofrsz&i;
        else exofrszR&i=exofrszR&i+0;
%end;
%do i=&MaxExchangeID %to &MaxExchangeID;
	BestBid = max(of exbidR1-exbidR&i);
	BestOfr = min(of exofrR1-exofrR&i);
%end;
%do i=1 %to &MaxExchangeID;
	if exbidR&i=BestBid then MaxBidDepth=max(MaxBidDepth,exbidszR&i);
	if exofrR&i=BestOfr then MaxOfrDepth=max(MaxOfrDepth,exofrszR&i);
	if exbidR&i=BestBid then TotalBidDepth=sum(TotalBidDepth,exbidszR&i);
	if exofrR&i=BestOfr then TotalOfrDepth=sum(TotalOfrDepth,exofrszR&i);
%end;
run;
%mend BBO;
%BBO;


data CompleteNBBO (keep=symbol date time
    BestBid BestOfr MaxBidDepth MaxOfrDepth TotalBidDepth TotalOfrDepth);
    set quote;
    if symbol eq lag(symbol)
        and date eq lag(date)
        and BestOfr eq lag(BestOfr)
        and BestBid eq lag(BestBid)
        and MaxOfrDepth eq lag(MaxOfrDepth)
        and MaxBidDepth eq lag(MaxBidDepth)
        and TotalOfrDepth eq lag(TotalOfrDepth)
        and TotalBidDepth eq lag(TotalBidDepth) then delete;
    if BestBid < .00001 then
        do;
        BestBid=.;
        BestOfr=.;
        MaxOfrDepth=.;
        MaxBidDepth=.;
        TotalOfrDepth=.;
        TotalBidDepth=.;
        end;
    else if BestOfr > 9999998 then
        do;
        BestBid=.;
        BestOfr=.;
        MaxOfrDepth=.;
        MaxBidDepth=.;
        TotalOfrDepth=.;
        TotalBidDepth=.;
        end;
run;

data CompleteNBBOinforce;
    set CompleteNBBO;
    type='Q';
	time + &quotedelay;
run;

data TradesandCorrespondingNBBO;
    set trade CompleteNBBOinforce;
	by symbol date time type;
run;

data TradesandCorrespondingNBBOv2 (drop=time BestOfr BestBid
     MaxOfrDepth MaxBidDepth TotalOfrDepth TotalBidDepth);
    set TradesandCorrespondingNBBO;
    by symbol date;
    retain quotetime BestOfr2 BestBid2 MaxOfrDepth2 MaxBidDepth2
        TotalOfrDepth2 TotalBidDepth2;
	if first.symbol or first.date and type='T' then quotetime=.;
	if first.symbol or first.date and type='T' then BestOfr2=.;
	if first.symbol or first.date and type='T' then BestBid2=.;
	if first.symbol or first.date and type='T' then MaxOfrDepth2=.;
	if first.symbol or first.date and type='T' then MaxBidDepth2=.;
	if first.symbol or first.date and type='T' then TotalOfrDepth2=.;
	if first.symbol or first.date and type='T' then TotalBidDepth2=.;
    if type='Q' then quotetime=time;else quotetime=quotetime;
    if type='Q' then BestOfr2=BestOfr;else BestOfr2=BestOfr2;
    if type='Q' then BestBid2=BestBid;else BestBid2=BestBid2;
    if type='Q' then MaxOfrDepth2=MaxOfrDepth;else MaxOfrDepth2=MaxOfrDepth2;
    if type='Q' then MaxBidDepth2=MaxBidDepth;else MaxBidDepth2=MaxBidDepth2;
    if type='Q' then TotalOfrDepth2=TotalOfrDepth;
        else TotalOfrDepth2=TotalOfrDepth2;
    if type='Q' then TotalBidDepth2=TotalBidDepth;
        else TotalBidDepth2=TotalBidDepth2;
    format quotetime time.;
run;

data BuySellIndicators;
    set TradesandCorrespondingNBBOv2;
    where type='T';
    midpoint=(BestOfr2+BestBid2)/2;
    if BestOfr2=BestBid2 then lock=1;else lock=0;
    if BestOfr2<BestBid2 then cross=1;else cross=0;
run;

data BuySellIndicators;
    set BuySellIndicators;
    by symbol date;
    direction=dif(price);
    if first.symbol then direction=.;
    if first.date then direction=.;
run;

data BuySellIndicators;
    set BuySellIndicators;
    retain direction2;
    if direction ne 0 then direction2=direction;
    else direction2=direction2;
run;

data BuySellIndicators (drop=direction);
    set BuySellIndicators;
	length BuySellLR BuySellEMO BuySellCLNV $4.;
    if direction2>0 then BuySellLR=1;
    if direction2<0 then BuySellLR=-1;
    if direction2=. then BuySellLR=.;
    if direction2>0 then BuySellEMO=1;
    if direction2<0 then BuySellEMO=-1;
    if direction2=. then BuySellEMO=.;
    if direction2>0 then BuySellCLNV=1;
    if direction2<0 then BuySellCLNV=-1;
    if direction2=. then BuySellCLNV=.;
run;

data BuySellIndicators;
    set BuySellIndicators;
    if lock=0 and cross=0 and price gt midpoint then BuySellLR=1;
    if lock=0 and cross=0 and price lt midpoint then BuySellLR=-1;
    if lock=0 and cross=0 and price=BestOfr2 then BuySellEMO=1;
    if lock=0 and cross=0 and price=BestBid2 then BuySellEMO=-1;
    ofr30=BestOfr2-.3*(BestOfr2-BestBid2);
    bid30=BestBid2+.3*(BestOfr2-BestBid2);
    if lock=0 and cross=0 and price le BestOfr2 and price ge ofr30
        then BuySellCLNV=1;
    if lock=0 and cross=0 and price le bid30 and price ge BestBid2
        then BuySellCLNV=-1;
run;

data BuySellIndicators;
    set BuySellIndicators;
    wEffectiveSpread_Dollar=(abs(price-midpoint))*2;
    wEffectiveSpread_Percent=abs(log(price)-log(midpoint))*2;

	* ANDREW EDIT: REMOVE OUTLIERS;
	if weffectivespread_percent > 0.40 then delete;

    dollar=price*size;
    wEffectiveSpread_Dollar_DW=wEffectiveSpread_Dollar*dollar;
    wEffectiveSpread_Dollar_SW=wEffectiveSpread_Dollar*size;
    wEffectiveSpread_Percent_DW=wEffectiveSpread_Percent*dollar;
    wEffectiveSpread_Percent_SW=wEffectiveSpread_Percent*size;
run;

data TSpread2;
    set BuySellIndicators;
    if lock=1 or cross=1 then delete;
run;

proc sql;
    create table EffectiveSpreads
    as select symbol,date,
    sum(dollar) as sumdollar,
    sum(size) as sumsize,
    mean(wEffectiveSpread_Dollar) as EffectiveSpread_Dollar_Ave,
    mean(wEffectiveSpread_Percent) as EffectiveSpread_Percent_Ave,
    sum(wEffectiveSpread_Dollar_DW) as waEffectiveSpread_Dollar_DW,
    sum(wEffectiveSpread_Dollar_SW) as waEffectiveSpread_Dollar_SW,
    sum(wEffectiveSpread_Percent_DW) as waEffectiveSpread_Percent_DW,
    sum(wEffectiveSpread_Percent_SW) as waEffectiveSpread_Percent_SW
    from TSpread2
    group by symbol,date
    order by symbol,date;
quit;

data EffectiveSpreads;
    set EffectiveSpreads;
    EffectiveSpread_Dollar_DW=waEffectiveSpread_Dollar_DW/sumdollar;
    EffectiveSpread_Dollar_SW=waEffectiveSpread_Dollar_SW/sumsize;
    EffectiveSpread_Percent_DW=waEffectiveSpread_Percent_DW/sumdollar;
    EffectiveSpread_Percent_SW=waEffectiveSpread_Percent_SW/sumsize;
	drop waEffectiveSpread_Dollar_DW waEffectiveSpread_Dollar_SW
         waEffectiveSpread_Percent_DW waEffectiveSpread_Percent_SW;
run;

proc sort data=effectivespreads; by effectivespread_percent_ave; run;

proc print data=effectivespreads; run;

data spread_issm_out; set EffectiveSpreads; run;

data _null_;
  dur = datetime() - &_timer_start;
  put 30*'-' / ' TOTAL DURATION:' dur time13.2 / 30*'-';
run;
