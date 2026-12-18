#!/bin/bash

. ./flow_include.sh

countall

#optional... look for posting processes to still be running?

function wait_retry {

stalled=0
stalled_value=-1
if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
    retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2>/dev/null | grep '^  {$' | wc -l`"
else
    retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2>/dev/null | sort -u | wc -l`"
fi

retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2>/dev/null | sort -u | wc -l`"
while [ $retry_msgcnt -gt 0 ]; do
        printf "${flow_test_name} Still %4s messages to retry, waiting...\n" "$retry_msgcnt"
        sleep 10
        if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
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

now="`date +%s`"
fmtime="`stat -c %Y ${CACHEDIR}/log/post_t_dd1_f00_01.log`"
how_old=$(( $now - $fmtime ))
logfname=${CACHEDIR}/log/post_t_dd1_f00_01.log
while [ ${how_old}  -lt 60 ]; do
    countall
    printf "Still posting...  post/t_dd1_f00: ${totshovel1} post/t_dd2_f00: ${totshovel2}\n"
    sleep 30
    now="`date +%s`"
    fmtime="`stat -c %Y ${logfname}`"
    how_old=$(( $now - $fmtime ))
    if [ ${how_old} -ge 60 ]; then
        logfname=${CACHEDIR}/log/post_t_dd2_f00_01.log
        fmtime="`stat -c %Y ${logfname}`"
        how_old=$(( $now - $fmtime ))
    fi
done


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


sleepytime=180
printf "\nwaiting $sleepytime for things to settle out\n"
sleep $sleepytime

date +'%s' >"${LOGDIR}/timestamp_end.txt"


printf "\n\nflow test ${flow_test_name} stopped. \n\n"

