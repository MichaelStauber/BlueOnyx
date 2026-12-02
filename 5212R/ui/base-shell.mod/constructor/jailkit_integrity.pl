#!/usr/bin/perl
# Boot/construct: policy reconcile (not full LDD) so chrooted SFTP works
# after reboot/migrate without waiting for cron.
my $script = '/usr/sausalito/sbin/jailkit_integrity.pl';
exit 0 unless -x $script;
exec($script, '--policy-only', '--quiet');
exit 0;

#
# Copyright (c) 2008-2026 Michael Stauber, SOLARSPEED.NET
# Copyright (c) 2008-2026 Team BlueOnyx, BLUEONYX.IT
# All Rights Reserved.
#
