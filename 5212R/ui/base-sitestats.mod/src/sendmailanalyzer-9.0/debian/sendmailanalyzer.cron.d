# Sendmail log reporting daily cache
0 1 * * *     root  /usr/bin/sa_cache > /dev/null 2>&1
# Daemon restart after maillog logrotate (cron jobs at 4:04 every day)
# Feel free to replace this line by an entry in /etc/logrotate.d/syslog
4 4 * * *     root  /etc/rc.d/init.d/sendmailanalyzer restart > /dev/null 2>&1
# On huge MTA you may want to have five minutes caching
*/5 * * * *   root  /usr/bin/sa_cache -a > /dev/null 2>&1

