#!/usr/bin/perl -I/usr/sausalito/perl -I/usr/sausalito/handlers/base/shell

use AM::Util;
use Sauce::Service;
use CCE;
use Jailkit;

my $cce = new CCE;
$cce->connectuds();

my ($oid) = $cce->find('System');
my ($AMoid) = $cce->find('ActiveMonitor');
my ($ok, $System) = $cce->get($oid);
my ($ok, $Jailkit) = $cce->get($oid, 'Jailkit');
my ($ok, $JailkitAM) = $cce->get($AMoid, 'Jailkit');

my %am_states = am_get_statecodes();

$jailkit_enabled_status = Sauce::Service::service_get_init("jailkit");

if ($Jailkit->{enabled} eq "1") {
    # Make sure jailkit is enabled:
    if ($jailkit_enabled_status == "0") {        
        Sauce::Service::service_set_init('jailkit', 'on');
    }
}
else {
    Sauce::Service::service_set_init('jailkit', 'off');
    ($ok) = $cce->update($AMoid, 'Jailkit',{
        'enabled' => '0',
        'monitor' => '0'
    });
}

$jailkit_daemon_status = `ps axf|grep /usr/sbin/jk_socketd|grep -v grep|wc -l`;
chomp($jailkit_daemon_status);

# An empty /etc/jailkit/jk_socketd.ini means "nothing to broker" - the same state systemd
# skips this unit on, via ConditionFileNotEmpty in the drop-in shipped by this package.
# Report it the same way here: no restart attempt, and no failure. "-s" is deliberately the
# identical test systemd applies, so the unit and the monitor cannot disagree about what
# "empty" means. A config with content is a genuine expectation that the daemon is running,
# and every check below keeps its full teeth: restart attempt, then RED if it stays down.
#
# The state is AM_STATE_NOINFO, not GREEN: a service that is deliberately not in play is
# "not applicable", which is what the other monitors report in the same situation
# (am_OpenDKIM and am_phpfpm* exit NOINFO when their service is not enabled). greenMsg is
# printed as well so the row is not left with an empty message, as am_OpenDKIM does.
my $jk_cfg = "/etc/jailkit/jk_socketd.ini";
if (!-s $jk_cfg) {
    # Still flag policy drift if jails/users exist without a usable jk_lsh policy.
    if (-r '/usr/sausalito/handlers/base/shell/Jailkit.pm') {
        my $st = eval { Jailkit::status($cce) };
        if ($st && $st->{drift}) {
            print $ENV{redMsg} if $ENV{redMsg};
            print "Jailkit policy drift (jk_lsh.ini host/jail mismatch or missing groups).\n";
            $cce->bye('SUCCESS');
            exit $am_states{AM_STATE_RED};
        }
    }
    print $ENV{greenMsg};
    $cce->bye('SUCCESS');
    exit $am_states{AM_STATE_NOINFO};
}

if ($jailkit_daemon_status eq "0") {
    # Service not running:

    # Perform action:
    if (-f "/usr/bin/systemctl") { 
        # Got Systemd: 
        # Please note: For jailkit we do not use systemctl with the --no-block option to
        # enqueue the call. We issue it directly and wait for the result.
        `/usr/bin/systemctl --job-mode=flush restart jailkit.service`; 
    } 
    else { 
        # Thank God, no Systemd: 
        `/sbin/service jailkit restart`;
    }
    # Now check again, on the same evidence we used to decide it was down. The previous
    # version used service_get_init(), which is `systemctl is-enabled` - that reports
    # whether the unit starts at boot, not whether the daemon is running, so the verdict
    # was inverted: RED for a running daemon on a disabled unit, GREEN for a dead daemon
    # on an enabled one. Ask the process, the same way the top of this script asks.
    $jailkit_daemon_status = `ps axf|grep /usr/sbin/jk_socketd|grep -v grep|wc -l`;
    chomp($jailkit_daemon_status);
    if ($jailkit_daemon_status == "0") {        
        print $ENV{redMsg};
        $cce->bye('SUCCESS'); 
        exit $am_states{AM_STATE_RED};
    }
}

# Daemon up (or recovered): check jk_lsh desired-state drift.
if (-r '/usr/sausalito/handlers/base/shell/Jailkit.pm') {
    my $st = eval { Jailkit::status($cce) };
    if ($@) {
        # Module load/runtime issue - do not false-red the whole AM row on eval noise
        # if daemon is fine; still prefer greenMsg for socketd.
    }
    elsif ($st && $st->{drift}) {
        print $ENV{redMsg} if $ENV{redMsg};
        print "Jailkit policy drift: ";
        print join('; ', @{ $st->{messages} || [] }) . "\n";
        $cce->bye('SUCCESS');
        exit $am_states{AM_STATE_RED};
    }
}

print $ENV{greenMsg};
$cce->bye('SUCCESS');
exit $am_states{AM_STATE_GREEN};

# 
# Copyright (c) 2019-2026 Michael Stauber, SOLARSPEED.NET
# Copyright (c) 2019-2026 Team BlueOnyx, BLUEONYX.IT
# All Rights Reserved.
# 
