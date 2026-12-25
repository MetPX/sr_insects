#!/bin/bash

. ../flow_utils.sh

printf "SR_DEV_APPNAME=${SR_DEV_APPNAME}, sarra_rs_version=${sarra_rs_version}\n"
if [ "${SR_DEV_APPNAME}" != "sr3rs" ]; then
  C_ALSO="`which sr_cpost`"

  if [ ! "${C_ALSO}" ]; then
     C_ALSO="`which sr3_cpost`"
  fi
else
  export SR_DEV_APPNAME=sr3rs
  C_ALSO="`which sr3rs_post`"
fi

# The directory we run the flow test scripts in...
tstdir="`pwd`"
httpdocroot=`cat $tstdir/.httpdocroot`
testdocroot="$HOME/sarra_devdocroot"

function countthem {
   if [ ! "${1}" ]; then
      tot=0
   else
      tot="${1}"
   fi
}

function chkargs {

   if [[ ! "${1}" || ! "${2}" ]]; then
      printf "test %2d FAILURE: blank results! ${3}\n" ${tno}
      return 2
   fi
   if [[ "${1:-0}" == 0 ]]; then
      printf "test %2d FAILURE: no successful results! ${3}\n" ${tno}
      return 2
   fi

   if [[ "${2:-0}" == 0 ]]; then
      printf "test %2d FAILURE: no successful results, 2nd item! ${3}\n" ${tno}
      return 2
   fi

   return 0
}

function calcres {
   #
   # calcres - Calculate test result.
   # 
   # logic:
   # increment test number (tno)
   # compare first and second totals, and report agreement if within some percent of one another.
   # see maxerr calculation... 
   # emit description based on agreement.  Arguments:
   # 1 - first total
   # 2 - second total 
   # 3 - test description string.
   # 4 - will retry flag.
   #
   
   tno=$((${tno}+1))

   chkargs "${1}" "${2}" "${3}"
   if [ $? -ne 0 ]; then
      return $?
   fi

   res=0

   mean=$(( ("${1:-0}"+"${2:-0}")/2 ))
   maxerr=$(( ${mean:-0} / 1000 ))

   min=$(( $mean - $maxerr ))
   max=$(( $mean + $maxerr ))

   if [ $1 -lt $min -o $2 -lt $min -o $1 -gt $max -o $1 -gt $max ]; then
	   printf "test %2d FAILURE: ${3}\n" ${tno}
      if [ "$4" ]; then
         tno=$((${tno}-1))
      fi    
      return 1
   else
      printf "test %2d success: ${3}\n" ${tno}
      passedno=$((${passedno}+1))
      return 0
   fi

}

function tallyres {
   # tallyres - All the results must be good.  99/100 is bad!
   # 
   # logic:
   # increment test number (tno)
   # compare first and second totals, and report agreement of one another.
   # emit description based on agreement.  Arguments:
   # 1 - value obtained 
   # 2 - value expected
   # 3 - test description string.

   tno=$((${tno}+1))

   if [ ${1} -ne ${2} -o ${2} -eq 0 ]; then
      printf "test %2d FAILURE: ${3}\n" ${tno}
      if [ "$4" ]; then
         tno=$((${tno}-1))
      fi    
      return 1
   else
      printf "test %2d success: ${3}\n" ${tno}
      passedno=$((${passedno}+1))
      return 0
   fi

}

function zerowanted {
   # zerowanted - this value must be zero... checking for bad things.
   # 
   # logic:
   # increment test number (tno)
   # compare first and second totals, and report agreement if within 10% of one another.
   # emit description based on agreement.  Arguments:
   # 1 - value obtained 
   # 2 - samplesize
   # 3 - test description string.

   tno=$((${tno}+1))

   if [ "${2:-0}" -eq 0 ]; then
      printf "test %2d FAILURE: no data! ${3}\n" ${tno}
      return
   fi

   if [ "${1:-0}" -gt 0 ]; then
      printf "test %2d FAILURE: ${1} ${3}\n" ${tno}
   else
      printf "test %2d success: ${1} ${3}\n" ${tno}
      passedno=$((${passedno}+1))
   fi
}

function sumlogs {

  pat="$1"
  shift
  tot=0
  for l in $*; do
     to_add="`grep -a "\[INFO\] $pat" $l | tail -1 | awk ' { print $5; }; '`"
     if [ "$to_add" ]; then
        tot=$((${tot}+${to_add}))
     fi
  done
}

function sumlogshistory {
  p="$1"
  shift
  if [[ $(ls $* 2>/dev/null) ]]; then
      reverse_date_logs=`ls $* | sort -n -r`

      for l in $reverse_date_logs; do
         if [[ ${tot} = 0 ]]; then
             sumlogs $p $l
         fi
      done
  fi
}


function countall {

  sumlogs msg_total $LOGDIR/${LGPFX}report_tsarra_f20_*.log
  totsarra="${tot}"

  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
       countthem "`grep -a 'flow posting message' "$LOGDIR"/post_t_dd1_f00_*.log | wc -l`"
  elif [ "${sarra_py_version:0:1}" == "3" ]; then
       countthem "`grep -a 'log after_post posted' "$LOGDIR"/post_t_dd1_f00_*.log | wc -l`"
  else
       countthem "`grep -a '\[INFO\] post_log' "$LOGDIR"/sr_post_t_dd1_f00_*.log | wc -l`"
  fi
  totshovel1="${tot}"

  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
       countthem "`grep -a 'flow posting message' "$LOGDIR"/post_t_dd2_f00_*.log | wc -l`"
       totshovel2="${tot}"

       countthem "`grep -a '::log::after_accept rejected: a file' "$LOGDIR"/post_t_dd2_f00_*.log | wc -l`"
       totshovel2rej="${tot}"

       #countthem "`grep -a after_work\ rejected  "$LOGDIR"/${LGPFX}sarra_download_f20_*.log | grep -v DEBUG | wc -l`"
       countthem "`grep -a 'rejected:.*304.*Not modified' "$LOGDIR"/${LGPFX}sarra_download_f20_*.log | wc -l`"
       totwinnowed="${tot}"
  elif [ "${sarra_py_version:0:1}" == "3" ]; then
       countthem "`grep -a 'log after_post posted' "$LOGDIR"/post_t_dd2_f00_*.log | wc -l`"
       totshovel2="${tot}"
       countthem "`grep -a 'rejected:.*404.*mask=' "$LOGDIR"/post_t_dd2_f00_*.log | wc -l`"
       totshovel2rej="${tot}"

       #countthem "`grep -a after_work\ rejected  "$LOGDIR"/${LGPFX}sarra_download_f20_*.log | grep -v DEBUG | wc -l`"
       countthem "`grep -a 'rejected:.*304.*Not modified' "$LOGDIR"/${LGPFX}sarra_download_f20_*.log | wc -l`"
       totwinnowed="${tot}"
  else
       countthem "`grep -a '\[INFO\] post_log' "$LOGDIR"/sr_post_t_dd2_f00_*.log | wc -l`"
       totshovel2="${tot}"
       countthem "`grep -a 'reject: mask=' "$LOGDIR"/sr_post_t_dd2_f00_*.log | wc -l`"
       totshovel2rej="${tot}"

       countthem "`grep -a rejected  "$LOGDIR"/${LGPFX}sarra_download_f20_*.log | grep -v DEBUG | wc -l`"
       totwinnowed="${tot}"
  fi


  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
       countthem "`grep -a 'flow posting message' "$LOGDIR"/${LGPFX}watch_f40_*.log | grep -v directory | wc -l`"
  elif [ "${sarra_py_version:0:1}" == "3" ]; then
       countthem "`grep -a 'log after_post posted' "$LOGDIR"/${LGPFX}watch_f40_*.log | grep -v directory | wc -l`"
  else
       countthem "`grep -a '\[INFO\] post_log' "$LOGDIR"/${LGPFX}watch_f40_*.log | wc -l`"
  fi
  totfilewatch="${tot}"

  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
      countthem "`grep -a 'flow posting message' "$LOGDIR"/${LGPFX}watch_f40_*.log | grep directory | wc -l`"
      totdirwatch="${tot}"

      # if running, 1 poll should be in wvip.
      countthem "`${SR_DEV_APPNAME} status | grep -a 'wVip' | wc -l `"
      totwvip="${tot}"

      countthem "`${SR_DEV_APPNAME} status poll/sftp_f62 poll/sftp_f63 | grep -a 'stop' | wc -l `"
      totPollStopped=${tot}

  elif [[ "${sarra_py_version}" > "3.00.52" ]]; then
      countthem "`grep -a 'after_post posted .* a directory with' ${LOGDIR}/${LGPFX}watch_f40_*.log | wc -l`"
      totdirwatch="${tot}"

      countthem "`${SR_DEV_APPNAME} status | grep -a 'wVip' | wc -l `"
      totwvip="${tot}"

      countthem "`${SR_DEV_APPNAME} status poll/sftp_f62 poll/sftp_f63 | grep -a 'stop' | wc -l `"
      totPollStopped=${tot}

  elif [[ "${sarra_py_version}" > "3.00.25" ]]; then
       countthem "`grep -a 'after_work directory ok' ${LOGDIR}/${LGPFX}watch_f40_*.log | awk ' { print $8; } ' | sort -u  | wc -l`"
       totdirwatch="${tot}"
  else
       echo "sr3 version too old to produce directory posts"
       totdirwatch=0
  fi

  totwatch=$((${totfilewatch}+${totdirwatch}))

  sumlogs msg_total $LOGDIR/${LGPFX}subscribe_amqp_f30_*.log
  totmsgamqp="${tot}"

  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
	  countthem "`grep -aE 'written ok' "$LOGDIR"/${LGPFX}subscribe_amqp_f30_*.log | wc -l`"
          totblockamqp=${tot}
	  countthem "`grep -aE 'flow::log worked ok' "$LOGDIR"/${LGPFX}subscribe_amqp_f30_*.log | wc -l`"
          totblockamqp=$(( ${totblockamqp:-0} + ${tot:-0} ))
  elif [ "${sarra_py_version:0:1}" == "3" ]; then
	  countthem "`grep -aE 'after_work (directory|downloaded) ok:' "$LOGDIR"/${LGPFX}subscribe_amqp_f30_*.log | wc -l`"
  else
      countthem "`grep -a '\[INFO\] file_log downloaded to:' "$LOGDIR"/${LGPFX}subscribe_amqp_f30_*.log | wc -l`"
  fi
  totfileamqp="${tot}"

  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
      countthem "`grep -a 'flow posting message' "$LOGDIR"/${LGPFX}sender_tsource2send_f50_*.log | grep directory | wc -l`"
      totdirsent=$((${tot}))
  elif [[ "${sarra_py_version}" > "3.00.25" ]]; then
      countthem "`grep -a 'log after_post posted' "$LOGDIR"/${LGPFX}sender_tsource2send_f50_*.log | grep \'m, | wc -l`"
      totdirsent="${tot}"
      countthem "`grep -a 'log after_post posted' "$LOGDIR"/${LGPFX}sender_tsource2send_f50_*.log | grep directory | wc -l`"
      totdirsent=$((${totdirsent}+${tot}))
  else
       totdirsent=0
  fi

  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
      countthem "`grep -a 'flow posting message' "$LOGDIR"/${LGPFX}sender_tsource2send_f50_*.log | grep -v directory | grep -v \'m, | wc -l`"
  elif [ "${sarra_py_version:0:1}" == "3" ]; then
      countthem "`grep -a 'log after_post posted' "$LOGDIR"/${LGPFX}sender_tsource2send_f50_*.log | grep -v directory | grep -v \'m, | wc -l`"
  else
      countthem "`grep -a '\[INFO\] post_log notice' "$LOGDIR"/${LGPFX}sender_tsource2send_f50_*.log | wc -l`"
  fi
  totfilesent="${tot}"
  totsent=$((${totfilesent}+${totdirsent}))

  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
      all_events='after_work (linked|directory|downloaded|removed|written from message) ok'
      countthem "`grep -aE "$all_events" "$LOGDIR"/${LGPFX}subscribe_rabbitmqtt_f31_*.log | wc -l`"
  elif [ "${sarra_py_version:0:1}" == "3" ]; then
      all_events="directory\ ok:|downloaded\ ok:|filtered\ ok:|written\ from\ message\ ok:"
      countthem "`grep -aE "$all_events" "$LOGDIR"/${LGPFX}subscribe_rabbitmqtt_f31_*.log | grep -v DEBUG | wc -l`"
  else
      no_hardlink_events='downloaded to:|symlinked to|removed'
      all_events="hardlink|$no_hardlink_events"
      countthem "`grep -aE "$all_events" "$LOGDIR"/${LGPFX}subscribe_rabbitmqtt_f31_*.log | grep -v DEBUG | wc -l`"
  fi
  totsubrmqtt="${tot}"

  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
      countthem "`grep -aE "directory ok:" "$LOGDIR"/${LGPFX}subscribe_rabbitmqtt_f31_*.log | wc -l`"
      totsubmqttDir="${tot}"
  else
      countthem "`grep -aE "directory\ ok:" "$LOGDIR"/${LGPFX}subscribe_rabbitmqtt_f31_*.log | grep -v DEBUG | wc -l`"
      totsubmqttDir="${tot}"
  fi

  countthem "`grep -aE "$all_events" "$LOGDIR"/${LGPFX}subscribe_u_sftp_f60_*.log | grep -v DEBUG | wc -l`"
  totsubu="${tot}"
  countthem "`grep -aE "$all_events" "$LOGDIR"/${LGPFX}subscribe_cp_f61_*.log | grep -v DEBUG | wc -l`"
  totsubcp="${tot}"
  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
      countthem "`grep -aE "$all_events" "$LOGDIR"/${LGPFX}subscribe_ftp_f70_*.log | grep -v DEBUG | wc -l`"
  elif [ "${sarra_py_version:0:1}" == "3" ]; then
      all_events="directory ok|downloaded ok"
      countthem "`grep -aE "$all_events" "$LOGDIR"/${LGPFX}subscribe_ftp_f70_*.log | grep -v DEBUG | wc -l`"
  else
      countthem "`grep -aE "$no_hardlink_events" "$LOGDIR"/${LGPFX}subscribe_ftp_f70_*.log | grep -v DEBUG | wc -l`"
  fi
  totsubftp="${tot}"

  countthem "`grep -aE "$all_events" "$LOGDIR"/${LGPFX}subscribe_q_f71_*.log | grep -v DEBUG | wc -l`"
  totsubq="${tot}"

  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
       countthem "`grep -a 'flow posting message' "$LOGDIR"/${LGPFX}poll_sftp_f62_*.log | wc -l`"
       totpoll1="${tot}"
       totpoll_mirrored="`grep -a ', now saved' "$LOGDIR"/${LGPFX}poll_sftp_f63_*.log | awk ' { print $18 } '|tail -1`"
  elif [ "${sarra_py_version:0:1}" == "3" ]; then
       countthem "`grep -a 'log after_post posted' "$LOGDIR"/${LGPFX}poll_sftp_f62_*.log | wc -l`"
       totpoll1="${tot}"
       totpoll_mirrored="`grep -a ', now saved' "$LOGDIR"/${LGPFX}poll_sftp_f63_*.log | awk ' { print $18 } '|tail -1`"
  else
       countthem "`grep -a '\[INFO\] post_log notice' "$LOGDIR"/${LGPFX}poll_sftp_f62_*.log | wc -l`"
       totpoll1="${tot}"
  fi

  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
       countthem "`grep -a 'flow posting message' $srposterlog | grep -v shim | wc -l`"
       totpost1="${tot}"
      
       countthem "`grep -a 'SR3RS_SHIM_EVENT kind=' $srposterlog | wc -l`"
       totshimpost1="${tot}"

       countthem "`grep -a 'flow posting message' $srposterlog | grep -v shim | wc -l`"
       totpost1="${tot}"
      
       countthem "`grep -a 'SR3RS_SHIM_EVENT kind=sha512 ' $srposterlog | wc -l`"
       totfileshimpost1="${tot}"
   
       countthem "`grep -a 'SR3RS_SHIM_EVENT kind=link ' $srposterlog | wc -l`"
       totlinkshimpost1="${tot}"
   
       #symlinks to directories, not shown by current output of shim library.
       #countthem "`grep -a 'SR3RS_SHIM_EVENT kind=directory ' $srposterlog | wc -l`"
       #totlinkdirshimpost1="${tot}"
   
       # unknown reason the linkdir one comes out zero when in a single quoted line... so make a file and wc that.
       grep -a 'SR3RS_SHIM_EVENT kind=directory ' $srposterlog  >${LOGDIR}/linkdirshimposts.log
       countthem "`wc -l <${LOGDIR}/linkdirshimposts.log`"
       totdirshimpost1="${tot}"
   
  elif [ "${sarra_py_version:0:1}" == "3" ]; then
       countthem "`grep -a 'log after_post posted' $srposterlog | grep -v shim | wc -l`"
       totpost1="${tot}"

       countthem "`grep -a '\[INFO\] shim published:' $srposterlog | grep -v \"link\" | grep -v \"directory\" | wc -l`"
       totfileshimpost1="${tot}"
       countthem "`grep -a '\[INFO\] shim published:' $srposterlog | grep \"link\" | grep -v \"directory\" | wc -l`"
       totlinkshimpost1="${tot}"
       countthem "`grep -a '\[INFO\] shim published:' $srposterlog | grep \"link\" | grep \"directory\" | wc -l`"
       totlinkdirshimpost1="${tot}"

       # unknown reason the linkdir one comes out zero when in a single quoted line... so make a file and wc that.
       grep -a '\[INFO\] shim published:' $srposterlog | grep \"directory\" | grep -v \"link\" >${LOGDIR}/linkdirshimposts.log
       countthem "`wc -l <${LOGDIR}/linkdirshimposts.log`"
       totdirshimpost1="${tot}"
  else
       countthem "`grep -a '\[INFO\] published:' $srposterlog | grep -v \"link\" | grep -v \"directory\" | wc -l`"
       totfileshimpost1="${tot}"
       countthem "`grep -a '\[INFO\] published:' $srposterlog | grep \"link\" | grep -v \"directory\" | wc -l`"
       totlinkshimpost1="${tot}"
       countthem "`grep -a '\[INFO\] published:' $srposterlog | grep \"link\" | grep \"directory\" | wc -l`"
       totlinkdirshimpost1="${tot}"

       countthem "`grep -a '\[INFO\] post_log notice' $srposterlog | grep -v shim | wc -l`"
       totpost1="${tot}"
  fi



  #echo "hoho! totdirshimpost1=${totdirshimpost1} totlinkdirshimpost=${totlinkdirshimpost1} totfileshimpost1=${totfileshimpost1} totlinkshimpost1=${totlinkshimpost1} "

  totshimpost1=$((${totfileshimpost1}+${totlinkshimpost1}+${totdirshimpost1}))

  #countthem "`grep -a '\[INFO\] post_log notice' "$LOGDIR"/${LGPFX}sarra_download_f20_*.log | wc -l`"
  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
      countthem "`grep -a 'flow::log accepted:' "$LOGDIR"/${LGPFX}sarra_download_f20_*.log | wc -l`"
      totsarx="${tot}"
      countthem "`grep -a 'rejected:.*304.*Not modified' "$LOGDIR"/${LGPFX}sarra_download_f20_*.log | wc -l`"
      totsarx=$((${totsarx}+${tot}))
      countthem "`grep -a 'flow posting message' "$LOGDIR"/${LGPFX}sarra_download_f20_*.log | wc -l`"
      totsarp="${tot}"
  elif [ "${sarra_py_version:0:1}" == "3" ]; then
      countthem "`grep -a 'after_accept accepted:' "$LOGDIR"/${LGPFX}sarra_download_f20_*.log | wc -l`"
      totsarx="${tot}"
      countthem "`grep -a 'rejected:.*304.*Not modified' "$LOGDIR"/${LGPFX}sarra_download_f20_*.log | wc -l`"
      totsarx=$((${totsarx}+${tot}))
      countthem "`grep -a 'log after_post posted' "$LOGDIR"/${LGPFX}sarra_download_f20_*.log | wc -l`"
      totsarp="${tot}"
  else
      countthem "`grep -a '\[INFO\] post_log notice' "$LOGDIR"/${LGPFX}sarra_download_f20_*.log | wc -l`"
      totsarp="${tot}"
      countthem "`grep -a 'received' "$LOGDIR"/${LGPFX}sarra_download_f20_*.log | wc -l`"
      totsarx="${tot}"
  fi

  if [[ ! "$C_ALSO" && ! -d "$SARRAC_LIB" ]]; then
     return
  fi

  #staticfilecount="`ls -lR ${SAMPLEDATA} | grep '^-r' | grep -v reject | wc -l`"

  staticdircount="`find ${SAMPLEDATA}/* -type d | grep -v reject | wc -l`"
  
  staticfilecount="`find ${SAMPLEDATA} -type f | grep -v reject | wc -l`"

  if [[ "${sarra_rs_version}" || "${sarra_py_version}" > "3.00.25" ]]; then
      staticfilecount=$((${staticfilecount}+${staticdircount}))
  else
      echo "FIXME: No dir events"
  fi

  rejectfilecount="`find ${SAMPLEDATA} -type f | grep reject | wc -l`"

  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
      countthem "`grep -a 'flow posting message' $LOGDIR/${LGPFX}cpost_pelle_dd1_f04_*.log | wc -l`"
      totcpelle04p="${tot}"

      countthem "`grep -a 'flow posting message' $LOGDIR/${LGPFX}cpost_pelle_dd2_f05_*.log | wc -l`"
      totcpelle05p="${tot}"

      countthem "`grep -a 'flow posting message' $LOGDIR/${LGPFX}cpump_xvan_f14_*.log | grep -v \"directory\" | wc -l`"
      totcvan14p="${tot}"

      countthem "`grep -a 'flow posting message' $LOGDIR/${LGPFX}cpump_xvan_f15_*.log | grep -v \"directory\" | wc -l`"
      totcvan15p="${tot}"

      countthem "`grep -a 'flow posting message' $LOGDIR/${LGPFX}cpost_veille_f34_*.log | grep -v \"directory\" | grep -v '\"size\":\"0\"' | awk '{ print $8 }' | wc -l`"
      totcveille="${tot}"
  elif [[ "${sarra_c_version}" > "3.00.51" ]]; then
      countthem "`grep -a '\[INFO\] cpost published:' $LOGDIR/${LGPFX}cpost_pelle_dd1_f04_*.log | wc -l`"
      totcpelle04p="${tot}"

      countthem "`grep -a '\[INFO\] cpost published:' $LOGDIR/${LGPFX}cpost_pelle_dd2_f05_*.log | wc -l`"
      totcpelle05p="${tot}"

      countthem "`grep -a '\[INFO\] cpump published:' $LOGDIR/${LGPFX}cpump_xvan_f14_*.log | grep -v \"directory\" | wc -l`"
      totcvan14p="${tot}"

      countthem "`grep -a '\[INFO\] cpump published:' $LOGDIR/${LGPFX}cpump_xvan_f15_*.log | grep -v \"directory\" | wc -l`"
      totcvan15p="${tot}"

      countthem "`grep -a '\[INFO\] cpost published:' $LOGDIR/${LGPFX}cpost_veille_f34_*.log | grep -v \"directory\" | grep -v '\"size\":\"0\"' | awk '{ print $8 }' | wc -l`"
      totcveille="${tot}"
  else
      countthem "`grep -a '\[INFO\] published:' $LOGDIR/${LGPFX}cpost_pelle_dd1_f04_*.log | wc -l`"
      totcpelle04p="${tot}"

      countthem "`grep -a '\[INFO\] published:' $LOGDIR/${LGPFX}cpost_pelle_dd2_f05_*.log | wc -l`"
      totcpelle05p="${tot}"

      countthem "`grep -a '\[INFO\] published:' $LOGDIR/${LGPFX}cpump_xvan_f14_*.log | grep -v \"directory\" | wc -l`"
      totcvan14p="${tot}"

      countthem "`grep -a '\[INFO\] published:' $LOGDIR/${LGPFX}cpump_xvan_f15_*.log | grep -v \"directory\" | wc -l`"
      totcvan15p="${tot}"

      countthem "`grep -a '\[INFO\] published:' $LOGDIR/${LGPFX}cpost_veille_f34_*.log | awk '{ print $7 }' | sort -u |wc -l`"
      totcveille="${tot}"
  fi

  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
      countthem "`grep -aE \"after_work downloaded ok\" $LOGDIR/${LGPFX}subscribe_cdnld_f21_*.log | wc -l`"
  elif [ "${sarra_py_version:0:1}" == "3" ]; then
      countthem "`grep -aE 'after_work downloaded ok' $LOGDIR/${LGPFX}subscribe_cdnld_f21_*.log | wc -l`"
  else
      countthem "`grep -a '\[INFO\] file_log downloaded ' $LOGDIR/${LGPFX}subscribe_cdnld_f21_*.log | wc -l`"
  fi
  totcdnld="${tot}"

  if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
      countthem "`grep -a 'downloaded ok' $LOGDIR/${LGPFX}subscribe_cfile_f44_*.log | wc -l`"
      # zero byte files should not be counted.
      zerobytefilesxferred="`grep -a 'downloaded ok' $LOGDIR/${LGPFX}subscribe_cfile_f44_*.log | grep 'size: 0' | wc -l`"
      tot=$((${tot}-${zerobytefilesxferred}))
  elif [ "${sarra_py_version:0:1}" == "3" ]; then
      countthem "`grep -a 'do_download downloaded ok' $LOGDIR/${LGPFX}subscribe_cfile_f44_*.log | wc -l`"
      # zero byte files should not be counted.
      zerobytefilesxferred="`grep 0--1 $LOGDIR/${LGPFX}subscribe_cfile_f44_*.log | wc -l`"
      tot=$((${tot}-${zerobytefilesxferred}))
  else
      countthem "`grep -a '\[INFO\] file_log downloaded ' $LOGDIR/${LGPFX}subscribe_cfile_f44_*.log | wc -l`"
  fi
  totcfile="${tot}"

  if [[ $(ls "$LOGDIR"/${LGPFX}shovel_pclean_f90*.log 2>/dev/null) ]]; then
      countthem "`grep -a '\[INFO\] post_log notice' "$LOGDIR"/${LGPFX}shovel_pclean_f90*.log | wc -l`"
      totpropagated="${tot}"
  else
      totpropagated="0"
  fi

  if [[ $(ls "$LOGDIR"/${LGPFX}shovel_pclean_f92*.log 2>/dev/null) ]]; then
      countthem "`grep -a '\[INFO\] post_log notice' "$LOGDIR"/${LGPFX}shovel_pclean_f92*.log | wc -l`"
      totremoved="${tot}"
  else
      totremoved="0"
  fi

  # flags when two lines include *msg_log received* (with no other message between them) indicating no user will know what happenned.
  awk 'BEGIN { lr=0; }; /msg_log received/ { lr++; print lr, FILENAME, $0 ; next; }; { lr=0; } '  $LOGDIR/${LGPFX}subscribe_*_f??_??.log  | grep -v '^1 ' >$missedreport
  missed_dispositions="`wc -l <$missedreport`"
}

messages_unacked="`rabbitmqadmin -H localhost -u bunnymaster -p ${adminpw} list queues name messages_unacknowledged | awk ' BEGIN {t=0;} (NR > 1)  && /_f[0-9][0-9]/ { t+=$4; }; END { print t; };'`"
messages_ready="`rabbitmqadmin -H localhost -u bunnymaster -p ${adminpw} list queues name messages_ready | awk ' BEGIN {t=0;} (NR > 1)  && /_f[0-9][0-9]/ { t+=$4; }; END { print t; };'`"
