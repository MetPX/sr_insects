#!/bin/bash

. ./flow_include.sh

function swap_poll {
   if [ "${SR_DEV_APPNAME}" == "sr3rs" ]; then
      sr3rs stop poll/sftp_f62 poll/sftp_f63
      mv ~/.config/sr3rs/poll/sftp_f62.conf ~/.config/sr3rs/poll_save.conf
      cp ~/.config/sr3rs/poll/sftp_f63.conf ~/.config/sr3rs/poll/sftp_f62.conf
      mv ~/.config/sr3rs/poll_save.conf ~/.config/sr3rs/poll/sftp_f63.conf 
      sr3rs start poll/sftp_f62 poll/sftp_f63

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

check_wsl=$(ps --no-headers -o comm 1)

# NOTE on the WSL test used below: `$(($check_wsl == "init"))` is ARITHMETIC,
# not a string comparison. bash reduces each side to an unset variable, so it is
# always 0 == 0 -> 1, and the `service` branch runs on both systemd and init
# hosts. The else branch is therefore dead code. Emit the state AFTER the
# if/else, or the status would never appear in the log. --no-pager matters when
# this is run from a terminal locally: without it status blocks on `less`.
echo "stopping $mqpbroker"

if [[ $(($check_wsl == "init")) ]]; then
	sudo service $mqpbroker stop
else
	sudo systemctl stop $mqpbroker
fi
sudo systemctl status --no-pager $mqpbroker
swap_poll 

echo "starting $mqpbroker"

if [[ $(($check_wsl == "init")) ]]; then
	sudo service $mqpbroker start
else
	sudo systemctl start $mqpbroker
fi
sudo systemctl status --no-pager $mqpbroker

sleep 10

echo "stopping $mqpbroker"

if [[ $(($check_wsl == "init")) ]]; then
	sudo service $mqpbroker stop
else
	sudo systemctl stop $mqpbroker
fi
sudo systemctl status --no-pager $mqpbroker

sleep 10
echo "starting $mqpbroker"

if [[ $(($check_wsl == "init")) ]]; then
	sudo service $mqpbroker start
else
	sudo systemctl start $mqpbroker
fi
sudo systemctl status --no-pager $mqpbroker

sleep 10
swap_poll 
sleep 10

echo "stopping $mqpbroker"

if [[ $(($check_wsl == "init")) ]]; then
	sudo service $mqpbroker stop
else
	sudo systemctl stop $mqpbroker
fi
sudo systemctl status --no-pager $mqpbroker

sleep 10

echo "starting $mqpbroker"

if [[ $(($check_wsl == "init")) ]]; then
	sudo service $mqpbroker start
else
	sudo systemctl start $mqpbroker
fi
sudo systemctl status --no-pager $mqpbroker

swap_poll 

countall

#optional... look for posting processes to still be running?
#15647 pts/0    S      0:00 /usr/bin/python3 /usr/bin/sr_post -config t_dd1_f00.conf /local/home/peter/src/sr_insects/samples/data
#15648 pts/0    S      0:00 /usr/bin/python3 /usr/bin/sr_post -config t_dd2_f00.conf /local/home/peter/src/sr_insects/samples/data
#
# sr3rs_post must be in the pattern: without it this loop matched nothing when
# SR_DEV_APPNAME=sr3rs, exited on the very first pass, and printed "posting
# completed..." while the posters were still running and feeding the retry queue
# below. restart_server/flow_limit.sh already lists it.
#
# Bounded because termination is not guaranteed: t_dd1/t_dd2/shim_f63/test2_f61
# all set `retryEmptyBeforeExit True`, so a poster only exits once its retry
# queues drain, which needs the broker. If the broker never comes back this loop
# would otherwise run until the job times out with nothing diagnosed.
poster_wait_max=48          # 48 * 10s = 8 minutes
running=1
count=0
while [ $running -gt 0 ]; do
  # can have sr_post, sr3_post, or sr3rs_post
  running="`ps ax | grep -aE '(sr_post|sr3_post|sr3rs_post)' | grep -E "t_dd|test2_f61" | wc -l`"
  printf "${flow_test_name} ${running} processes still posting... %d\n" $count
  count=$((${count}+1))
  if [ ${count} -gt ${poster_wait_max} ]; then
     printf "\n    ERROR: posters still running after %d minutes, giving up waiting.\n\n" $(( poster_wait_max * 10 / 60 ))
     flow_limit_diagnose
     exit 1
  fi
  sleep 10
done
printf "posting completed...\n"

# The stall detector below only fires on EXACTLY the same count five times in a
# row. That is fine when nothing is changing, but while new messages keep
# failing the count keeps moving and it never trips -- which is what happened in
# CI (15299 -> 15303 -> 15363, straight through to the 40 minute job timeout).
# The hard bound below catches that case.
#
# The count is also not a message count under sr3rs: retry queues are written as
# pretty-printed JSON while Python writes one JSON message per line, so this is a
# count of distinct lines. Treat it as a rough progress indicator only.
stalled=0
stalled_value=-1
retry_wait_max=16           # 16 * 30s = 8 minutes
retry_wait_count=0
retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2>/dev/null | sort -u | wc -l`"
while [ $retry_msgcnt -gt 0 ]; do
        printf "${flow_test_name} Still %4s messages to retry, waiting...\n" "$retry_msgcnt"
        sleep 30
        retry_msgcnt="`cat "$CACHEDIR"/*/*_f[0-9][0-9]/*retry* 2> /dev/null | sort -u | wc -l`"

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

need_to_wait="`grep heartbeat config/*/*.conf| awk ' BEGIN { h=0; } { if ( $2 > h ) h=$2;  } END { print h*3; }; '`"
echo "No messages left in queues... wait 3* maximum heartbeat ( ${need_to_wait} ) of any configuration to be sure it is finished."

sleep ${need_to_wait}

date +'%s' >"${LOGDIR}/timestamp_end.txt"


printf "\n\nflow test ${flow_test_name} stopped. \n\n"

