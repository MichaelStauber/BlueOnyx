#!/usr/bin/perl -I/usr/sausalito/perl -I/usr/sausalito/handlers/base/shell
#
# Reconcile BlueOnyx Jailkit desired state (host jk_lsh.ini + jail mirrors,
# optional full binary repair). Logic lives in Jailkit.pm.
#

use strict;
use warnings;
use CCE;
use Jailkit;

my $quiet = 0;
my $if_due = 0;
my $force = 0;
my $dry_run = 0;
my $full = 0;
my $policy_only = 0;
my $status_only = 0;
my $site = '';

for (my $i = 0; $i < @ARGV; $i++) {
    my $arg = $ARGV[$i];
    if ($arg eq '--help' || $arg eq '-h') {
        print <<'HELP';
Usage: jailkit_integrity.pl [options]

Reconcile Jailkit policy (host jk_lsh.ini + in-jail copies) and optionally
repair jail binaries after OS package updates.

  --help, -h      Show this help
  --quiet         Suppress normal output
  --policy-only   Host policy + mirror only (default if neither --full nor --status)
  --full          Also repair missing binaries/libraries (jk_cp / jk_init)
  --if-due        With --full: run full repair only if last full run > 24h
  --force         Ignore the full-run daily guard
  --dry-run       Do not write files or repair jails
  --status        Read-only drift report (exit 1 if drift)
  --site siteN    Limit --full binary repair to one site (host policy and
                  jail mirror stay global)
HELP
        exit 0;
    }
    $quiet = 1 if $arg eq '--quiet';
    $if_due = 1 if $arg eq '--if-due';
    $force = 1 if $arg eq '--force';
    $dry_run = 1 if $arg eq '--dry-run';
    $full = 1 if $arg eq '--full';
    $policy_only = 1 if $arg eq '--policy-only';
    $status_only = 1 if $arg eq '--status';
    if ($arg =~ /^--site=(.+)$/) {
        $site = $1;
    }
    elsif ($arg eq '--site' && defined $ARGV[$i + 1] && $ARGV[$i + 1] !~ /^-/) {
        $site = $ARGV[$i + 1];
        $i++;
    }
}

if (!$full && !$status_only) {
    $policy_only = 1;
}

my $cce = new CCE;
$cce->connectuds();

if ($status_only) {
    my $st = Jailkit::status($cce);
    if (!$quiet) {
        print 'host_default=' . ($st->{host_has_default} ? 'yes' : 'no') . "\n";
        print 'sites=' . join(',', @{ $st->{sites} || [] }) . "\n";
        print 'missing_groups=' . join(',', @{ $st->{missing_groups} || [] }) . "\n";
        print 'drift=' . ($st->{drift} ? 'yes' : 'no') . "\n";
        for my $m (@{ $st->{messages} || [] }) {
            print "  $m\n";
        }
        for my $j (@{ $st->{jails} || [] }) {
            printf "  jail %s/%s exists=%d default=%d cmp=%d path=%s\n",
                $j->{site}, $j->{kind}, $j->{exists}, $j->{has_default}, $j->{cmp_ok}, $j->{root};
        }
        for my $u (@{ $st->{orphan_users} || [] }) {
            print "  user $u->{user} site=$u->{site} jk_chrootsh without host group\n";
        }
        if (defined $st->{socketd_ok}) {
            print 'socketd_ok=' . ($st->{socketd_ok} ? 'yes' : 'no') . "\n";
            for my $x (@{ $st->{socketd_extra} || [] }) {
                print "  socketd extra $x\n";
            }
            for my $x (@{ $st->{socketd_missing} || [] }) {
                print "  socketd missing $x\n";
            }
        }
    }
    $cce->bye($st->{drift} ? 'FAIL' : 'SUCCESS');
    exit($st->{drift} ? 1 : 0);
}

my $do_full = 0;
if ($full) {
    if ($force || !$if_due || Jailkit::full_due(86400)) {
        $do_full = 1;
    }
    elsif (!$quiet) {
        print "Full integrity not due (<24h); running policy-only.\n";
    }
}

my $result = Jailkit::reconcile(
    cce             => $cce,
    policy_only     => 1,
    full            => $do_full,
    dry_run         => $dry_run,
    quiet           => $quiet,
    include_orphans => 1,
    site            => $site,
);

$cce->bye($result->{ok} ? 'SUCCESS' : 'FAIL');
exit($result->{ok} ? 0 : 1);

#
# Copyright (c) 2008-2026 Michael Stauber, SOLARSPEED.NET
# Copyright (c) 2008-2026 Team BlueOnyx, BLUEONYX.IT
# All Rights Reserved.
#
