#!/bin/bash

. ./flow_include.sh

function swap_poll {
   if [ "${SR_DEV_APPNAME}" == "sr4p" ]; then
      sr4p stop ${flow_test_name}/poll/sftp_f62 ${flow_test_name}/poll/sftp_f63
      mv ~/.config/sr4p/poll/sftp_f62.conf ~/.config/sr4p/poll_save.conf
      cp ~/.config/sr4p/poll/sftp_f63.conf ~/.config/sr4p/poll/sftp_f62.conf
      mv ~/.config/sr4p/poll_save.conf ~/.config/sr4p/poll/sftp_f63.conf 
      sr4p start ${flow_test_name}/poll/sftp_f62 ${flow_test_name}/poll/sftp_f63

   elif [ "${sarra_py_version:0:1}" == "3" ]; then

      echo "switching active poll config: polls in wVip `sr3 status | grep -a 'wVip' | wc -l`"
      sr3 stop poll/sftp_f62 poll/sftp_f63
      mv ~/.config/sr3/poll/sftp_f62.conf ~/.config/sr3/poll_save.conf
      cp ~/.config/sr3/poll/sftp_f63.conf ~/.config/sr3/poll/sftp_f62.conf
      mv ~/.config/sr3/poll_save.conf ~/.config/sr3/poll/sftp_f63.conf 
      sr3 start poll/sftp_f62 poll/sftp_f63
   fi
}

# Print what explains a wait that ran out of time: the broker's own state plus
# the connection errors that starved the flows. Called by the bounded loops
# below, so a run that previously sat until the 40 minute job timeout instead
# fails fast with the cause in the log (and therefore in the uploaded artifact).
function flow_limit_diagnose {
   printf "\n---- flow_limit diagnosis ----\n"
   printf "broker: %s\n\n" "${mqpbroker}"
   sudo systemctl status --no-pager ${mqpbroker} 2>&1 | sed 's/^/    /'

   printf "\n    connection errors by message:\n"
   grep -ah 'Connection refused\|Connection timed out\|Moth not connected' "${LOGDIR}"/*.log 2>/dev/null \
      | sed -E 's/^[0-9T:+-]+ //' | sort | uniq -c | sort -rn | head -8 | sed 's/^/      /'

   printf "\n    last lines of the poster logs:\n"
   tail -n 3 "${LOGDIR}"/post_t_dd*_*.log 2>/dev/null | sed 's/^/      /'

   printf '%s\n\n' "---- end diagnosis ----"
}



if [ "${sarra_py_version:0:1}" == "3" ]; then
    #broker_protocol=`sr3 show sarra/download_f20 | awk " /\'broker\':/ { print; }; " |  sed "s/.*broker.: .//;s/:.*//"`
    broker_protocol="`grep '^declare env MQP' ~/.config/sr3/default.conf | sed 's/.*MQP=//'`"
    if [ "$broker_protocol" = "mqtt" ]; then
        mqpbroker=mosquitto
    else
        mqpbroker=rabbitmq-server
    fi
else
    mqpbroker=rabbitmq-server
fi

echo "stopping $mqpbroker"

sudo systemctl stop $mqpbroker
sudo systemctl status --no-pager $mqpbroker
swap_poll 

echo "starting $mqpbroker"

# jobs on github started failing with runnervm5g69j systemd[1]: rabbitmq-server.service: Failed with result 'start-limit-hit'.
# so added the reset-failed to try to correct.
sudo systemctl reset-failed rabbitmq-server
sudo systemctl start $mqpbroker
sudo systemctl status --no-pager $mqpbroker

sleep 10

echo "stopping $mqpbroker"

sudo systemctl stop $mqpbroker
sudo systemctl reset-failed rabbitmq-server
sudo systemctl status --no-pager $mqpbroker

sleep 10
echo "starting $mqpbroker"

sudo systemctl start $mqpbroker
sudo systemctl status --no-pager $mqpbroker

sleep 10
swap_poll 
sleep 10

echo "stopping $mqpbroker"

sudo systemctl stop $mqpbroker
sudo systemctl reset-failed rabbitmq-server
sudo systemctl status --no-pager $mqpbroker

sleep 10

echo "starting $mqpbroker"

sudo systemctl start $mqpbroker
sudo systemctl status --no-pager $mqpbroker

swap_poll 

countall

#optional... look for posting processes to still be running?
#15647 pts/0    S      0:00 /usr/bin/python3 /usr/bin/sr_post -config t_dd1_f00.conf /local/home/peter/src/sr_insects/samples/data
#15648 pts/0    S      0:00 /usr/bin/python3 /usr/bin/sr_post -config t_dd2_f00.conf /local/home/peter/src/sr_insects/samples/data
#
# sr4p_post must be in the pattern: without it this loop matched nothing when
# SR_DEV_APPNAME=sr4p, exited on the very first pass, and printed "posting
# completed..." while the posters were still running and feeding the retry queue
# below. restart_server/flow_limit.sh already lists it.
#
# Bounded because termination is not guaranteed: t_dd1/t_dd2/shim_f63/test2_f61
# all set `retryEmptyBeforeExit True`, so a poster only exits once its retry
# queues drain, which needs the broker. If the broker never comes back this loop
# would otherwise run until the job times out with nothing diagnosed.
# ALSO cpost/pelle_dd* ... forgot those, some jobs failed because of that.
#

# wait for post/t_dd* logs to be done.

LOGD=${LOGDIR}
for logfname in ${LOGD}post_t_dd1_f00_01.log ${LOGD}post_t_dd2_f00_01.log ${LOGD}cpost_pelle_dd1_f04_01.log ${LOGD}cpost_pelle_dd2_f05_01.log
do
    fmtime="`stat -c %Y ${LOGDIR}/post_t_dd1_f00_01.log`"
    now="`date +%s`"
    how_old=$(( $now - $fmtime ))
    while [ ${how_old}  -lt 60 ]
    do
        countall
        printf "Still posting...  post/t_dd1_f00: ${totshovel1} post/t_dd2_f00: ${totshovel2} \n"
        printf "Still posting...  ${logfname} is only ${how_old} \n"
        sleep 30
        now="`date +%s`"
        fmtime="`stat -c %Y ${logfname}`"
        how_old=$(( $now - $fmtime ))
        if [ ${how_old} -ge 60 ]; then
            logfname=${LOGDIR}/post_t_dd2_f00_01.log
            fmtime="`stat -c %Y ${logfname}`"
            how_old=$(( $now - $fmtime ))
        fi
    done
    printf "ok ${logfname} is now old enough.\n"
done
printf "poster processes completed\n"


# The stall detector below only fires on EXACTLY the same count five times in a
# row. That is fine when nothing is changing, but while new messages keep
# failing the count keeps moving and it never trips -- which is what happened in
# CI (15299 -> 15303 -> 15363, straight through to the 40 minute job timeout).
# The hard bound below catches that case.
#
# The count is also not a message count under sr4p: retry queues are written as
# pretty-printed JSON while Python writes one JSON message per line, so this is a
# count of distinct lines. Treat it as a rough progress indicator only.
stalled=0
stalled_value=-1
retry_wait_max=16           # 16 * 30s = 8 minutes
retry_wait_count=0
if [ "${SR_DEV_APPNAME}" == "sr4p" ]; then
    retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2>/dev/null | grep '^  {$' | wc -l`"
else
    retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2>/dev/null | sort -u | wc -l`"
fi
while [ $retry_msgcnt -gt 0 ]; do
        printf "${flow_test_name} Still %4s messages to retry, waiting...\n" "$retry_msgcnt"
        sleep 30
        if [ "${SR_DEV_APPNAME}" == "sr4p" ]; then
            retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2>/dev/null | grep '^  {$' | wc -l`"
        else
            retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2> /dev/null | sort -u | wc -l`"
        fi

        retry_wait_count=$((${retry_wait_count}+1))
        if [ ${retry_wait_count} -gt ${retry_wait_max} ]; then
              printf "\n    ERROR: retry queue did not drain within %d minutes, giving up.\n\n" $(( retry_wait_max * 30 / 60 ))
              flow_limit_diagnose
              exit 1
        fi

        if [ "${stalled_value}" == "${retry_msgcnt}" ]; then
              stalled=$((stalled+1));
              if [ "${stalled}" == 5 ]; then
                 printf "\n    Warning some retries stalled, skipping..., might want to check the logs\n\n"
                 retry_msgcnt=0
              fi
        else
              stalled_value=$retry_msgcnt
              stalled=0
        fi

done

#queued_msgcnt="`rabbitmqadmin -H localhost -u bunnymaster -p ${adminpw} -f tsv list queues | awk ' BEGIN {t=0;} (NR > 1)  && /_f[0-9][0-9]/ { t+=$(23); }; END { print t; };'`"
# Also unbounded. Note it fails *open* when the broker is down: rabbitmqadmin
# returns nothing, `[ "" -gt 0 ]` errors and the loop just falls through. The
# bound below is for the opposite case -- broker up, but messages that never
# drain.
queue_wait_max=24           # 24 * 10s = 4 minutes
queue_wait_count=0
queued_msgcnt="`rabbitmqadmin -H localhost -u bunnymaster -p ${adminpw} -f tsv list queues | awk ' BEGIN {t=0;} (NR > 1)  && /_f[0-9][0-9]/ { t+=$2; }; END { print t; };'`"
while [ $queued_msgcnt -gt 0 ]; do
        queues_with_msgs="`rabbitmqadmin -H localhost -u bunnymaster -p ${adminpw} -f tsv list queues | awk ' BEGIN {t=0;} (NR > 1)  && /_f[0-9][0-9]/ && ( $2 > 0 ) { print $1; };' | sed ':a;N;$!ba;s/\\n/, /g' `"
	printf "%s" "$queues_with_msgs" > /tmp/rstest
        printf "${flow_test_name} Still %4s messages (in queues: %s) flowing, waiting...\n" "$queued_msgcnt" "$queues_with_msgs"
        sleep 10
        queued_msgcnt="`rabbitmqadmin -H localhost -u bunnymaster -p ${adminpw} -f tsv list queues | awk ' BEGIN {t=0;} (NR > 1)  && /_f[0-9][0-9]/ { t+=$2; }; END { print t; };'`"

        queue_wait_count=$((${queue_wait_count}+1))
        if [ ${queue_wait_count} -gt ${queue_wait_max} ]; then
              printf "\n    ERROR: broker queues still held messages after %d minutes, giving up.\n\n" $(( queue_wait_max * 10 / 60 ))
              flow_limit_diagnose
              exit 1
        fi
done


for tree in $testdocroot/downloaded_by_sub_amqp $testdocroot/downloaded_by_sub_u $testdocroot/sent_by_tsource2send $testdocroot/recd_by_srpoll_test1 $testdocroot/posted_by_srpost_test2 $testdocroot/posted_by_shim $testdocroot/cfr $testdocroot/cfile
do
    # Wait until the tree's newest filesystem change is at least 60 seconds old.
    # Include directories so an empty-but-existing output tree can become quiet.
    if [ ! -d "$tree" ]; then
        printf "tree %s does not exist\n" "$tree" >&2
        exit 1
    fi
    while true; do
        newest_ctime=$(find "$tree" -printf '%C@\n' 2>/dev/null | \
            awk 'BEGIN { newest = 0 } $1 > newest { newest = $1 } END { if (newest) printf "%.0f\n", int(newest) }')
        now=$(date +%s)
        if [ -n "$newest_ctime" ]; then
            how_old=$((now - newest_ctime))
        else
            how_old=0
        fi
        if [ "$how_old" -ge 60 ]; then
            break
        fi
        printf "tree ${tree} still changing, newest files is ${how_old} seconds old. \n"
        sleep 10
    done
    printf "tree: ${tree} looks quiet now.\n"
done

#need_to_wait="`grep heartbeat config/*/*.conf| awk ' BEGIN { h=0; } { if ( $2 > h ) h=$2;  } END { print h*2; }; '`"
#echo "No messages left in queues... wait 2* maximum heartbeat ( ${need_to_wait} ) of any configuration to be sure it is finished."
#sleep ${need_to_wait}

date +'%s' >"${LOGDIR}/timestamp_end.txt"


printf "\n\nflow test ${flow_test_name} stopped. \n\n"

