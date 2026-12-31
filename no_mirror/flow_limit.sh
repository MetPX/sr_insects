#!/bin/bash

. ./flow_include.sh

countall

#optional... look for posting processes to still be running?

function wait_retry {

stalled=0
stalled_value=-1

if [ "${SR_DEV_APPNAME}" == "sr4p" ]; then
    retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2>/dev/null | grep '^  {$' | wc -l`"
else
    retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2>/dev/null | sort -u | wc -l`"
fi

while [ $retry_msgcnt -gt 0 ]; do
        printf "Still %4s messages to retry, waiting...\n" "$retry_msgcnt"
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

#queued_msgcnt="`rabbitmqadmin -H localhost -u bunnymaster -p ${adminpw} -f tsv list queues | awk ' BEGIN {t=0;} (NR > 1)  && /_f[0-9][0-9]/ { t+=$(23); }; END { print t; };'`"
queued_msgcnt="`rabbitmqadmin -H localhost -u bunnymaster -p ${adminpw} -f tsv list queues | awk ' BEGIN {t=0;} (NR > 1)  && /_f[0-9][0-9]/ { t+=$2; }; END { print t; };'`"
while [ $queued_msgcnt -gt 0 ]; do
        queues_with_msgs="`rabbitmqadmin -H localhost -u bunnymaster -p ${adminpw} -f tsv list queues | awk ' BEGIN {t=0;} (NR > 1)  && /_f[0-9][0-9]/ && ( $2 > 0 ) { print $1; };' | sed ':a;N;$!ba;s/\\n/, /g' `"
        printf "${flow_test_name} Still %4s messages (in queues: %s) flowing, waiting...\n" "$queued_msgcnt" "$queues_with_msgs"
        sleep 10
        queued_msgcnt="`rabbitmqadmin -H localhost -u bunnymaster -p ${adminpw} -f tsv list queues | awk ' BEGIN {t=0;} (NR > 1)  && /_f[0-9][0-9]/ { t+=$2; }; END { print t; };'`"

        wait_retry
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
            
# all is 1125.
while [ ${totsubq} -lt 1100 ]
do          
    printf "subscribe/q_f71 (the slowest one) has only ${totsubq}, downloads so far. waiting...\n"
    sleep 30 
    countall
done    
printf "subscribe/q_f71 has ${totsubq}, pretty much done\n"



date +'%s' >"${LOGDIR}/timestamp_end.txt"



printf "\n\nflow test ${flow_test_name} stopped. \n\n"

