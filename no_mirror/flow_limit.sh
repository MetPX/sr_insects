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

while [ $retry_msgcnt -gt 0 ]; do
        printf "Still %4s messages to retry, waiting...\n" "$retry_msgcnt"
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
    # find the newest file in the tree.
    newest_file="`find ${tree} -type f | xargs ls -al --time-style full-iso | cut --characters=33- | sort | tail -1 | awk '{print $4;}'`"
    fmtime="`stat -c %Y ${newest_file}`"
    now="`date +%s`"
    how_old=$(( $now - $fmtime ))
    while [ ${how_old}  -lt 60 ]
    do
        printf "tree ${tree} still changing \n"
        sleep 10
        newest_file="`find ${tree} -type f | xargs ls -al | cut --characters=33- | sort | tail -1 | awk '{print $4;}'`"
        fmtime="`stat -c %Y ${newest_file}`"
        now="`date +%s`"
        how_old=$(( $now - $fmtime ))
   done
   printf "tree: ${tree} looks quiet now.\n"
done


date +'%s' >"${LOGDIR}/timestamp_end.txt"



printf "\n\nflow test ${flow_test_name} stopped. \n\n"

