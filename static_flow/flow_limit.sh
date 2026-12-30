#!/bin/bash

. ./flow_include.sh



#optional... look for posting processes to still be running?

function wait_retry {

stalled=0
stalled_value=-1
if [ "${SR_DEV_APPNAME}" == "sr4p" ]; then
    retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2>/dev/null | grep '^  {$' | wc -l`"
else
    retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2>/dev/null | sort -u | wc -l`"
fi

retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2>/dev/null | sort -u | wc -l`"
while [ $retry_msgcnt -gt 0 ]; do
        printf "${flow_test_name} Still %4s messages to retry, waiting...\n" "$retry_msgcnt"
        sleep 10
        if [ "${SR_DEV_APPNAME}" == "sr4p" ]; then
            retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2>/dev/null | grep '^  {$' | wc -l`"
        else
            retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2>/dev/null | sort -u | wc -l`"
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

}

# wait for post/t_dd* logs to be done.

LOGD=${CACHEDIR}/log/
for logfname in ${LOGD}post_t_dd1_f00_01.log ${LOGD}post_t_dd2_f00_01.log ${LOGD}cpost_pelle_dd1_f04_01.log ${LOGD}cpost_pelle_dd2_f05_01.log 
do
    fmtime="`stat -c %Y ${logfname}`"
    now="`date +%s`"
    how_old=$(( $now - $fmtime ))
    while [ ${how_old}  -lt 60 ]
    do
        countall
        printf "Still posting...  post/t_dd1_f00: ${totshovel1} post/t_dd2_f00: ${totshovel2} \n"
        printf "Still posting...  ${logfname} is only ${how_old} seconds old.\n"
        sleep 30
        now="`date +%s`"
        fmtime="`stat -c %Y ${logfname}`"
        how_old=$(( $now - $fmtime ))
    done
    printf "ok ${logfname} is now old enough.\n"
done

while [ ${totsubq} -lt 1430 ]
do
    printf "subscribe/q_f71 (the slowest one) has only ${totsubq}, downloads so far. waiting...\n" 
    sleep 30
    countall
done
printf "subscribe/q_f71 has ${totsubq}, pretty much done\n" 

function wait_bunny { 
    # wait for rabbitmq quiescence.
    #queued_msgcnt="`rabbitmqadmin -H localhost -u bunnymaster -p ${adminpw} -f tsv list queues | awk ' BEGIN {t=0;} (NR > 1)  && /_f[0-9][0-9]/ { t+=$(23); }; END { print t; };'`"
    queued_msgcnt="`rabbitmqadmin -H localhost -u bunnymaster -p ${adminpw} -f tsv list queues | awk ' BEGIN {t=0;} (NR > 1)  && /_f[0-9][0-9]/ { t+=$2; }; END { print t; };'`"
    while [ "${queued_msgcnt:-0}" -gt 0 ]; do
            queues_with_msgs="`rabbitmqadmin -H localhost -u bunnymaster -p ${adminpw} -f tsv list queues | awk ' BEGIN {t=0;} (NR > 1)  && /_f[0-9][0-9]/ && ( $2 > 0 ) { print $1; };' | sed ':a;N;$!ba;s/\\n/, /g' `"
            printf "${flow_test_name} rabbitmq broker Still %4s messages (in queues: %s) flowing, waiting...\n" "$queued_msgcnt" "$queues_with_msgs"
            sleep 10
            queued_msgcnt="`rabbitmqadmin -H localhost -u bunnymaster -p ${adminpw} -f tsv list queues | awk ' BEGIN {t=0;} (NR > 1)  && /_f[0-9][0-9]/ { t+=$2; }; END { print t; };'`"
            wait_retry
    done
    echo "rabbitmq broker presumed quiescent"
}

function wait_marangouin { 
    # wait for mosquitto quiescence
    baseline_message_count="`mosquitto_sub -h localhost -u bunnymaster -P ${adminpw} -C 1 -t '$SYS/broker/retained messages/count'`"
    echo "mosquitto baseline has ${baseline_message_count} messages"
    queued_msgcnt="`mosquitto_sub -h localhost -u bunnymaster -P ${adminpw} -C 1 -t '$SYS/broker/store/messages/count'`"
    messages_left=$(( ${queued_msgcnt:-0} - ${baseline_message_count:-0} ))
    while [ "${messages_left:-0}" -gt 1 ]; do
        printf "${flow_test_name}, mosquitto broker Still %4s messages flowing, waiting...\n" "${messages_left:-0}"
        wait_retry
        sleep 10
        queued_msgcnt="`mosquitto_sub -h localhost -u bunnymaster -P ${adminpw} -C 1 -t '$SYS/broker/store/messages/count'`"
        baseline_message_count="`mosquitto_sub -h localhost -u bunnymaster -P ${adminpw} -C 1 -t '$SYS/broker/retained messages/count'`"
        messages_left=$(( ${queued_msgcnt:-0} - ${baseline_message_count:-0} ))
    done
    echo "mosquitto broker presumed quiescent"

}






wait_bunny
wait_marangouin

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
        wait_bunny
        wait_marangouin
    done
    printf "tree: ${tree} looks quiet now.\n"
done


#sleepytime=180
#printf "\nwaiting $sleepytime for things to settle out\n"
#sleep $sleepytime

date +'%s' >"${LOGDIR}/timestamp_end.txt"


printf "\n\nflow test ${flow_test_name} stopped. \n\n"

