#!/usr/bin/perl -I/usr/sausalito/perl
# $Id: virtual_host.pl
# handle the creation of configuration files for individual vhosts
#

use CCE;
use Sauce::Config;
use Sauce::Util;
use Sauce::Service;
use Base::Httpd qw(httpd_get_vhost_conf_file);
use FileHandle;

# Debugging switch:
$DEBUG = "0";
if ($DEBUG) {
    use Sys::Syslog qw( :DEFAULT setlogsock);
    use Data::Dumper;
    &debug_msg("Debugging enabled for virtual_host.pl\n");
}

my $cce = new CCE;

$cce->connectfd();

my $vhost = $cce->event_object();
my $vhost_new = $cce->event_new();
my $vhost_old = $cce->event_old();

# write SSL configuration in /etc/httpd/conf/vhosts/siteX, not use mod_perl

#
### Get all Parameters from CODB that we need:
#

my ($void) = $cce->find('Vsite', {'name' => $vhost->{name}});
my ($ok, $vsite) = $cce->get($void);
my ($ok, $userwebs) = $cce->get($void, 'USERWEBS');
my ($ok, $LOGS) = $cce->get($void, 'LOGS');
my ($PHPoid) = $cce->find('PHP');
my ($ok, $PHP_server) = $cce->get($PHPoid);

my ($ok, $PHP_Vsite) = $cce->get($void, "PHPVsite");
my ($ok, $vsite_php) = $cce->get($void, "PHP");
my ($ok, $vhost_ssl) = $cce->get($void, 'SSL');
my ($ok, $cgi) = $cce->get($void, 'CGI');
my ($ok, $ssi) = $cce->get($void, 'SSI');
my ($ok, $redirect) = $cce->get($void, 'REDIRECT');
my ($ok, $java) = $cce->get($void, 'Java');
my ($ok, $NginxVsite) = $cce->get($void, 'Nginx');
my ($ok, $vsite_disk) = $cce->get($void, "Disk");

$vhost->{basedir} = $vsite->{basedir};
# Please note: 'Vsite' has 'basedir', while 'VirtualHost' has 'documentRoot'. And 'documentRoot' is in /web:
# If the Vsite has a webrootdir override (set by a WHAM webrootdir app), use it:
if ($vsite->{webrootdir} && $vsite->{webrootdir} ne "") {
    $vhost->{documentRoot} = $vsite->{basedir} . '/wwwroot/web/' . $vsite->{webrootdir};
}
else {
    $vhost->{documentRoot} = $vsite->{basedir} . '/wwwroot/web';
}
my ($ok, $ssl) = $cce->get($void, 'SSL');
$vhost->{ssl_expires} = $ssl->{expires};

# Get "System" . "Web":
my ($oid) = $cce->find('System');
my ($ok, $System) = $cce->get($oid, '');
my ($ok, $objWeb) = $cce->get($oid, 'Web');
my ($ok, $Nginx) = $cce->get($oid, 'Nginx');
my ($ok, $tzdata) = $cce->get($oid, "Time");
my $timezone = $tzdata->{'timeZone'};

# Extra PHP location:
my $extra_PHP_basepath = '/home/solarspeed/';

# Location of php.ini - may get overridden by thirdparty_check():
my $php_ini = "/etc/php.ini";

my $php_fpm_socket_path = '';

#
### PHP Version related static defines:
#
%php_handlers = (
                    'PHPOS' => 'x-httpd-suphp',
                    'PHP56' => 'x-httpd-suphp-5.6',
                    'PHP70' => 'x-httpd-suphp-7.0',
                    'PHP71' => 'x-httpd-suphp-7.1',
                    'PHP72' => 'x-httpd-suphp-7.2',
                    'PHP73' => 'x-httpd-suphp-7.3',
                    'PHP74' => 'x-httpd-suphp-7.4',
                    'PHP80' => 'x-httpd-suphp-8.0',
                    'PHP81' => 'x-httpd-suphp-8.1',
                    'PHP82' => 'x-httpd-suphp-8.2',
                    'PHP83' => 'x-httpd-suphp-8.3',
                    'PHP84' => 'x-httpd-suphp-8.4',
                    'PHP85' => 'x-httpd-suphp-8.5',
                    'PHP86' => 'x-httpd-suphp-8.6',
                    'PHP90' => 'x-httpd-suphp-9.0',
                    'PHP91' => 'x-httpd-suphp-9.1',
                    'PHP92' => 'x-httpd-suphp-9.2',
                    'PHP93' => 'x-httpd-suphp-9.3',
                    'PHP94' => 'x-httpd-suphp-9.4',
                    );

# Known PHP versions:
%known_php_versions = (
                        'PHP56' => '5.6',
                        'PHP70' => '7.0',
                        'PHP71' => '7.1',
                        'PHP72' => '7.2',
                        'PHP73' => '7.3',
                        'PHP74' => '7.4',
                        'PHP80' => '8.0',
                        'PHP81' => '8.1',
                        'PHP82' => '8.2',
                        'PHP83' => '8.3',
                        'PHP84' => '8.4',
                        'PHP85' => '8.5',
                        'PHP86' => '8.6',
                        'PHP90' => '9.0',
                        'PHP91' => '9.1',
                        'PHP92' => '9.2',
                        'PHP93' => '9.3',
                        'PHP94' => '9.4',
                        );

# Known PHP-FPM pool ports:
%known_pool_ports = (
                        'OS' => '9000',
                        'PHP56' => '8956',
                        'PHP70' => '8957',
                        'PHP71' => '8958',
                        'PHP72' => '8959',
                        'PHP73' => '8960',
                        'PHP74' => '8961',
                        'PHP80' => '8967',
                        'PHP81' => '8968',
                        'PHP82' => '8969',
                        'PHP83' => '8970',
                        'PHP84' => '8971',
                        'PHP85' => '8972',
                        'PHP86' => '8973',
                        'PHP90' => '8974',
                        'PHP91' => '8975',
                        'PHP92' => '8976',
                        'PHP93' => '8977',
                        'PHP94' => '8978',
                        );

# Known PHP Services:
%known_php_services = (
                        'PHP56' => 'php-fpm-5.6',
                        'PHP70' => 'php-fpm-7.0',
                        'PHP71' => 'php-fpm-7.1',
                        'PHP72' => 'php-fpm-7.2',
                        'PHP73' => 'php-fpm-7.3',
                        'PHP74' => 'php-fpm-7.4',
                        'PHP80' => 'php-fpm-8.0',
                        'PHP81' => 'php-fpm-8.1',
                        'PHP82' => 'php-fpm-8.2',
                        'PHP83' => 'php-fpm-8.3',
                        'PHP84' => 'php-fpm-8.4',
                        'PHP85' => 'php-fpm-8.5',
                        'PHP86' => 'php-fpm-8.6',
                        'PHP90' => 'php-fpm-9.0',
                        'PHP91' => 'php-fpm-9.1',
                        'PHP92' => 'php-fpm-9.2',
                        'PHP93' => 'php-fpm-9.3',
                        'PHP94' => 'php-fpm-9.4',
                        );

# HTTP and SSL ports:
$httpPort = "80";
if ($objWeb->{'httpPort'}) {
    $httpPort = $objWeb->{'httpPort'};
}
$sslPort = "443";
if ($objWeb->{'sslPort'}) {
    $sslPort = $objWeb->{'sslPort'};
}

$HSTS = '0';
$HSTS_head = "";
$HSTS_tail = "";
$HSTS_line = '';
if ($objWeb->{'HSTS'} == '1') {
    $HSTS = $objWeb->{'HSTS'};
    $HSTS_head = "Header always set Strict-Transport-Security";
    $HSTS_tail = "max-age=15768000";
    $HSTS_line = $HSTS_head . ' "' . $HSTS_tail .';"';
}

&debug_msg("HTTP Port: $httpPort\n");
&debug_msg("SSL Port: $sslPort\n");
&debug_msg("HSTS: $HSTS\n");
&debug_msg("Base::Httpd::vhost_dir: $Base::Httpd::vhost_dir\n");
&debug_msg("vhost->{name}: $vhost->{name}\n");

# make sure the directory exists before trying to edit the file
if (!-d $Base::Httpd::vhost_dir)
{
    Sauce::Util::makedirectory($Base::Httpd::vhost_dir);
    Sauce::Util::chmodfile(0751, $Base::Httpd::vhost_dir);
}

if (!Sauce::Util::editfile(
        httpd_get_vhost_conf_file($vhost->{name}), *edit_vhost, $vhost))
{
    $cce->bye('FAIL', '[[base-apache.cantEditVhost]]');
    exit(1);
}

Sauce::Util::chmodfile(0644, httpd_get_vhost_conf_file($vhost->{name}));

# create include file
my $include_file = httpd_get_vhost_conf_file($vhost->{name}) . '.include';
if (!-e $include_file) {
    my $fh = new FileHandle(">$include_file");
    if ($fh) {
    print $fh "# ${include_file}\n";
    print $fh "# user customizations can be added here.\n\n";
    $fh->close();
    }
    Sauce::Util::chmodfile(0644, $include_file);
}

$cce->bye('SUCCESS');
exit(0);

#
### Subs:
#

sub edit_vhost
{
    my ($in, $out, $vhost) = @_;

    my $site_root = $vhost->{documentRoot};
    $site_root =~ s/\/web$//;

    my $include_file = httpd_get_vhost_conf_file($vhost->{name}) . '.include';

    #
    ### 'Web Server Aliases' & 'Web Server Alias redirects':
    #

    $aliasRewrite = '';
    $aliasRewriteSSL = '';
    &debug_msg("Before trigger.\n");
    my $ServerAlias = '';
    my @webAliases = ();
    if ($vsite->{webAliases}) {
        @webAliases = $cce->scalar_to_array($vsite->{webAliases});
        @cleanedWebAliases = ();

        # Check if there is a Subdomain with this webAlias:
        foreach my $wal (@webAliases) {
            @subs = $cce->find('Subdomains', { 'group' => $vhost->{name},  'hostname' => '',  'domainname' => $wal});
            $size = @subs;
            if ( $size > 0 ) {
                &debug_msg("Skipping Alias as a Subdomain uses it: $wal\n");
                next;
            }
            else {
                push(@cleanedWebAliases, $wal);
            }
        }

        $ServerAlias = 'ServerAlias ' . join(' ', @cleanedWebAliases);
        $nginx_ServerAlias = join(' ', @webAliases);
        &debug_msg("ServerAlias: $ServerAlias\n");
    }

    if (($vsite->{webAliases}) && ($vsite->{webAliasRedirects} eq "0")) {
        &debug_msg("After trigger.\n");
        foreach $alias (@webAliases) {
            &debug_msg("Alias alt: $alias\n");
            if ($alias =~ /^\*\.(.+)/) {
                # Wildcard-Alias: Match any Subdomain
                $aliasRewrite .= "RewriteCond %{HTTP_HOST}                !^.+\." . quotemeta($1) . "(:$httpPort)?\$ [NC]\n";
                $aliasRewriteSSL .= "RewriteCond %{HTTP_HOST}                !^.+\." . quotemeta($1) . "(:$sslPort)?\$ [NC]\n";
            }
            else {
                $alias =~ s/^\*/\\*/g;
                &debug_msg("Alias neu: $alias\n");
                $aliasRewrite .= "RewriteCond %{HTTP_HOST}                !^$alias(:$httpPort)?\$ [NC]\n";
                $aliasRewriteSSL .= "RewriteCond %{HTTP_HOST}                !^$alias(:$sslPort)?\$ [NC]\n";
            }
        }
    }

    #
    ### Check if we have protected Email Autodiscover-Aliases:
    #

    my $has_autoconfig_alias   = 0;
    my $has_autodiscover_alias = 0;
    foreach my $a (@webAliases) {
        next unless defined $a && $a ne '';
        $has_autoconfig_alias   = 1 if ($a =~ /^autoconfig\./i);
        $has_autodiscover_alias = 1 if ($a =~ /^autodiscover\./i);
    }

    my $no_auto_redirect_http = '';
    my $no_auto_redirect_ssl  = '';

    if ($vhost->{email_autoconfig} eq '1') {
        &debug_msg("email_autoconfig is enabled!\n");
        if ($has_autoconfig_alias) {
            $no_auto_redirect_http .= "RewriteCond %{HTTP_HOST}                !^autoconfig\\.[^:]+(:$httpPort)?\$ [NC]\n";
            $no_auto_redirect_ssl  .= "RewriteCond %{HTTP_HOST}                !^autoconfig\\.[^:]+(:$sslPort)?\$ [NC]\n";
        }

        if ($has_autodiscover_alias) {
            $no_auto_redirect_http .= "RewriteCond %{HTTP_HOST}                !^autodiscover\\.[^:]+(:$httpPort)?\$ [NC]\n";
            $no_auto_redirect_ssl  .= "RewriteCond %{HTTP_HOST}                !^autodiscover\\.[^:]+(:$sslPort)?\$ [NC]\n";
        }
    }
    else {
        &debug_msg("email_autoconfig is disabled!\n");
    }

    if (($vsite->{webAliases}) && ($vsite->{webAliasRedirects} eq "0")) {
        &debug_msg("After trigger.\n");
        foreach $alias (@webAliases) {
            &debug_msg("Alias alt: $alias\n");
            $alias =~ s/^\*/\\*/g;
            &debug_msg("Alias neu: $alias\n");
            $aliasRewrite .= "RewriteCond %{HTTP_HOST}                !^$alias(:$httpPort)?\$ [NC]\n";
            $aliasRewriteSSL .= "RewriteCond %{HTTP_HOST}                !^$alias(:$sslPort)?\$ [NC]\n";
        }
    }

    # Never redirect autoconfig/autodiscover if present as aliases
    $aliasRewrite    .= $no_auto_redirect_http;
    $aliasRewriteSSL .= $no_auto_redirect_ssl;

    #
    ### USERWEBS:
    #

    my $userDirStatus = '   UserDir disabled';
    if ($userwebs->{enabled}) {
        $userDirStatus = '   UserDir enabled';
    }
    $conf_userwebs = "<IfModule mod_userdir.c>\n$userDirStatus\n</IfModule>";

    #
    ### LOGS:
    #

    if ($LOGS->{enabled}) {
        $logging_line = "# Web Access logs are enabled";
        $logging_line_nginx = "# Web Access logs are enabled";
    }
    else {
        $logging_line = "CustomLog /dev/null common\nErrorLog /dev/null";
        $logging_line_nginx = "access_log off;\n    error_log off;";
    }

    #
    ### Vsite PHP Settings - including parsing of the php.d directory:
    #

    ######################################## Start vsite/php.d parsing stuff ##########################################

    #
    ## PHP Application related extra-settings:
    #

    $platform = $PHP_server->{'PHP_version'};
    if ($platform >= "5.3") {
        # More modern PHP found:
        $legacy_php = "0";
    }
    else {
        # Older PHP found:
        $legacy_php = "1";
    }

    # Find out homedir of the Vsite:
    &debug_msg("site_dir: $vsite->{basedir}\n");
    $custom_php_include_dir = $vsite->{basedir} . "/wwwroot/php.d";
    &debug_msg("custom_php_include_dir $custom_php_include_dir\n");
    if (!-d $custom_php_include_dir) {
        system("mkdir $custom_php_include_dir");
    }
    if (-d $custom_php_include_dir) {
        system('chown', '-R', "root.$vsite->{name}", $custom_php_include_dir);
        system('chmod', '-R', "0644", $custom_php_include_dir);
    }

    # Start sane:
    @php_vars_that_need_changing = ();
    @php_vars_that_need_changing_the_hard_way = ();
    @app_php_vars = ();
    $vsite_php_settings_writeoff_extra = {};
    $fpm_php_loosen = {};

    # GUI supported PHP flags that we check against:
    @php_gui_supported = qw/register_globals safe_mode safe_mode_gid max_execution_time max_input_time memory_limit post_max_size upload_max_filesize allow_url_fopen allow_url_include/;

    # Do we have custom HTTPD config? Eg PHP settings?
    if (-d $custom_php_include_dir) {
        foreach my $fp (glob("$custom_php_include_dir/*.ini")) {
            open my $fh, "<", $fp or die "can't read open '$fp': $OS_ERROR";
            while (<$fh>) {
                &debug_msg("Processing $fp with content: $_ \n");
                my $record = _php_d_parse_line($_);
                push @app_php_vars, $record if defined $record;
            }
            close $fh or die "can't read close '$fp': $OS_ERROR";
        }
    }

    # Walk through the PHP config we inherited from the conf file:
    foreach (@app_php_vars) {
        ($php_operator, $php_flag, $php_value) = split(/\|/, $_, 3);
        if ((length($php_operator) gt "0") && (length($php_flag) gt "0") && (length($php_value) gt "0")) {
            &debug_msg("Debug1: $php_operator - $php_flag - $php_value \n");
        
            # Check if the flag from conf file is amongst the supported GUI flags:
            if (grep $_ eq $php_flag, @php_gui_supported) {
                &debug_msg("Debug2: App wants $php_flag set to $php_value, but Vsite has $php_flag set to $PHP_Vsite->{$php_flag} \n");
        
                # Check if we really need to bump the sites PHP settings for this 
                # parameter, or if the desired setting is worse than what we already have:
        
                # 'php_admin_flag' are usually 'On' or 'Off'. In our cases 'Off' is the safe and therefore preferred setting:
                if ($php_operator eq "php_admin_flag") {
                    if (($php_value =~ /^On$/i) && ($PHP_Vsite->{$php_flag} eq "Off")) {
                    &debug_msg("Debug3: App wants $php_flag 'On' which is usually 'Off'. \n");
                    push(@php_vars_that_need_changing, ("$php_operator|$php_flag|$php_value"));
                    }
                    else {
                        &debug_msg("Debug3: Ignoring request to change $php_flag to 'On' as it is already 'On'. \n");
                    }
                }
                # 'php_admin_value' that we care about are usually numerical with optional unit:
                if (($php_operator eq "php_admin_value") || ($php_operator eq "php_value")) {
        
                    # We need to strip the optional unit 'M' from the end of our values:
                    undef $value_worker;
                    undef $value_worker_gui;
                    if ($php_value =~ /^\d+M$/i) { 
                        $value_worker = substr($php_value, 0, -1);
                    }
                    else {
                        $value_worker = $php_value;
                    }
                    if ($PHP_Vsite->{$php_flag} =~ /^\d+M$/i) { 
                        $value_worker_gui = substr($PHP_Vsite->{$php_flag}, 0, -1);
                    }
                    else {
                        $value_worker_gui = $PHP_Vsite->{$php_flag};
                    }
        
                    # Now compare if the desired value is greater than what the GUI already has set:
                    if ($value_worker > $value_worker_gui) {
                        push(@php_vars_that_need_changing, ("$php_operator|$php_flag|$php_value"));
                        &debug_msg("Debug4: App wants $php_flag set to $value_worker, but GUI has it set to $value_worker_gui. \n");
                    }
                    else {
                        &debug_msg("Debug4: Ignoring request to change $php_flag to $value_worker. \n");
                    }
                }
            }
            else {
                # When we get here, then this means that the App config file contained options which the GUI doesn't support.
                # So we need to take care of them the old fashioned way and store them away separately for now:
                &debug_msg("Pushing $php_operator|$php_flag|$php_value \n");
                if (!$vsite_php_settings_writeoff_extra->{"$php_flag"}) {
                    # Preventing duplicates, first one wins.
                    if (($php_operator eq "php_admin_value") || ($php_operator eq "php_admin_flag") || ($php_operator eq "php_value") || ($php_operator eq "php_flag")) {
                        if ((length($php_operator) gt "0") && (length($php_flag) gt "0") && (length($php_value) gt "0")) {
                            push(@php_vars_that_need_changing_the_hard_way, ("$php_operator|$php_flag|$php_value"));
                            $vsite_php_settings_writeoff_extra->{"$php_flag"} = "$php_value";
                        }
                    }
                }
            }
        }
    }

    # At this point we looped through all the supported PHP vars. Push them to the GUI using supported methods:
    $easy_way = scalar(@php_vars_that_need_changing);
    if ($easy_way > 0) {
        $php_gui_writeoff = {};
        foreach (@php_vars_that_need_changing) {
            ($php_operator, $php_flag, $php_value) = split(/\|/, $_, 3);
            &debug_msg("Pushing $php_flag - $php_value for the easy way. \n");
            $php_gui_writeoff->{"$php_flag"} = "$php_value";
        }
    }

    # Now we need to take care of any PHP related settings that are not handled directly by CODB:
    $hard_way = scalar(@php_vars_that_need_changing_the_hard_way);
    if ($hard_way > 0) {
        &debug_msg("There are $hard_way unsupported flags left to settle.\n");
        $php_extra_cfg  = "";
        $php_fpm_extra_cfg  = "";
        foreach (@php_vars_that_need_changing_the_hard_way) {
            ($php_operator, $php_flag, $php_value) = split(/\|/, $_, 3);
            if (($php_operator eq "php_admin_value") || ($php_operator eq "php_admin_flag") || ($php_operator eq "php_value") || ($php_operator eq "php_flag")) {
                if ((length($php_operator) gt "0") && (length($php_flag) gt "0") && (length($php_value) gt "0")) {
                    $php_extra_cfg .=  "$php_operator $php_flag $php_value\n";
                    # Allowlisted keys are emitted with the generator lines.
                    # Appending them here would only add a second, losing line.
                    if (!_fpm_php_allowlisted($php_flag)) {
                        $php_fpm_extra_cfg .=  "$php_operator" . '[' . "$php_flag" . ']' . " = $php_value\n";
                    }
                    &debug_msg("$php_operator $php_flag $php_value\n");
                }
            }
        }
    }

    # FPM pool only. Does not write CODB. DSO ($php_extra_cfg) and suPHP
    # ($vsite_php_settings_writeoff_extra) stay on the previous path.
    $fpm_php_loosen = _fpm_php_loosen(\@app_php_vars, $PHP_Vsite);

    ######################################## End vsite/php.d parsing stuff ##########################################

    ######################################## Start: General PHP Handling   ##########################################

    #
    ## Check for presence of third party extra PHP versions:
    #
    
    # Check if known extra PHP versions are present. If so, update CODB accordingly:
    if (defined($PHPoid)) {
        for $phpVer (keys %known_php_versions) {
            $phpFpmPath = $extra_PHP_basepath . "php-" . $known_php_versions{$phpVer} . "/sbin/php-fpm";
            $phpBinaryPath = $extra_PHP_basepath . "php-" . $known_php_versions{$phpVer} . "/bin/php";
            $known_php_inis{$phpVer} = $extra_PHP_basepath . "php-" . $known_php_versions{$phpVer} . "/etc/php.ini";
            $reportedVersion = `$phpBinaryPath -v|grep "(cli)"|awk {'print \$2'}`;
            chomp($reportedVersion);
            $seen_php_versions{$phpVer} = $reportedVersion;
            $seen_php_versions{$reportedVersion} = $phpVer;
            $phpPEARpath{$phpVer} = $extra_PHP_basepath . "php-" . $known_php_versions{$phpVer} . "/share/pear";
            # Add FPM pool files to the mix:
            $xpool_file = '/etc/php-fpm-' . $known_php_versions{$phpVer} . '.d/www.conf';
            $xpool_directory = '/etc/php-fpm-' . $known_php_versions{$phpVer} . '.d/';
            if ( -f $xpool_file ) {
                $known_php_fpm_pool_files{$phpVer} = $xpool_file;
                $known_php_fpm_pool_directories{$phpVer} = $xpool_directory;
                $known_php_fpm_pool_services{$phpVer} = 'php-fpm-' . $known_php_versions{$phpVer};
            }
            else {
                &debug_msg("Not adding $xpool_file as it's not there! \n");
            }
        }
    }
    else {
        $cce->bye('FAIL');
        exit(1);
    }

    # Add the OS related PHP into the mix as well:
    $known_php_inis{'PHPOS'} = $php_ini;
    $seen_php_versions{'PHPOS'} = $PHP_server->{'PHP_version_os'};
    $seen_php_versions{$PHP_server->{'PHP_version_os'}} = 'PHPOS';
    $phpPEARpath{'PHPOS'} = "/usr/share/pear";
    $known_php_fpm_pool_files{'PHPOS'} = '/etc/php-fpm.d/www.conf';
    $known_php_fpm_pool_directories{'PHPOS'} = '/etc/php-fpm.d/';
    $known_php_fpm_pool_services{'PHPOS'} = 'php-fpm';

    # Check for presence of third party config file:
    &thirdparty_check;

    if ((!defined $vsite_php->{'version'}) || ($vsite_php->{'version'} eq "")) {
        $vsite_php->{'version'} = $seen_php_versions{$PHP_server->{'PHP_version'}};
    }

    &debug_msg("Vsite is supposed to be using $vsite_php->{'version'} and " . $seen_php_versions{$vsite_php->{'version'}} . " \n");

    # Find out what 'open_basedir' needs to be set to:
    &open_basedir_handling;

    ######################################## End: General PHP Handling   ##########################################

    ######################################## Start: PHP Vsite Config    ##########################################

    my $PHP_Config_Lines = "# BEGIN PHP SECTION.  DO NOT EDIT MARKS OR IN BETWEEN.\n";

    ## Note: On 5211R and newer we don't have the PHP DSO, so we can't set the PHP flags!
    if (($vsite_php->{"enabled"} eq "1") && ($System->{'productBuild'} eq "5210R")) {

        # Making sure 'safe_mode_include_dir' has the bare minimum defaults:
        @smi_temporary = split(":", $PHP_Vsite->{"safe_mode_include_dir"});
        @smi_baremetal_minimums = ('/usr/sausalito/configs/php/', '.');
        @smi_temp_joined = (@smi_temporary, @smi_baremetal_minimums);
        
        # Remove duplicates:
        foreach my $var ( @smi_temp_joined ){
            if ( ! grep( /$var/, @safe_mode_include_dir ) ){
                push(@safe_mode_include_dir, $var );
            }
        }
        $PHP_Vsite->{"safe_mode_include_dir"} = join(":", @safe_mode_include_dir);

        # Making sure 'safe_mode_allowed_env_vars' has the bare minimum defaults:
        @smaev_temporary = split(",", $PHP_Vsite->{"safe_mode_allowed_env_vars"});
        @smi_baremetal_minimums = ('PHP_','_HTTP_HOST','_SCRIPT_NAME','_SCRIPT_FILENAME','_DOCUMENT_ROOT','_REMOTE_ADDR','_SOWNER');
        @smaev_temp_joined = (@smaev_temporary, @smi_baremetal_minimums);
        
        # Remove duplicates:
        foreach my $var ( @smaev_temp_joined ){
            if ( ! grep( /$var/, @safe_mode_allowed_env_vars ) ){
                push(@safe_mode_allowed_env_vars, $var );
            }
        }
        $PHP_Vsite->{"safe_mode_allowed_env_vars"} = join(",", @safe_mode_allowed_env_vars);

        if ($legacy_php == "1") {
            # These options only apply to PHP versions prior to PHP-5.3:
            if ($PHP_Vsite->{"safe_mode"} ne "") {
                $PHP_Config_Lines .= 'php_admin_flag safe_mode ' . $PHP_Vsite->{"safe_mode"} . "\n"; 
            }
            if ($PHP_Vsite->{"safe_mode_gid"} ne "") {
                $PHP_Config_Lines .= 'php_admin_flag safe_mode_gid ' . $PHP_Vsite->{"safe_mode_gid"} . "\n";
            }
            if ($PHP_Vsite->{"safe_mode_allowed_env_vars"} ne "") {
                $PHP_Config_Lines .= 'php_admin_value safe_mode_allowed_env_vars ' . $PHP_Vsite->{"safe_mode_allowed_env_vars"} . "\n"; 
            }
            if ($PHP_Vsite->{"safe_mode_exec_dir"} ne "") {
                $PHP_Config_Lines .= 'php_admin_value safe_mode_exec_dir ' . $PHP_Vsite->{"safe_mode_exec_dir"} . "\n"; 
            }

            if ($PHP_Vsite->{"safe_mode_include_dir"} ne "") {
                $PHP_Config_Lines .= 'php_admin_value safe_mode_include_dir ' . $PHP_Vsite->{"safe_mode_include_dir"} . "\n"; 
            }
            if ($PHP_Vsite->{"safe_mode_protected_env_vars"} ne "") {
                $PHP_Config_Lines .= 'php_admin_value safe_mode_protected_env_vars ' . $PHP_Vsite->{"safe_mode_protected_env_vars"} . "\n"; 
            }
        }

        if ($PHP_Vsite->{"register_globals"} ne "") {
            $PHP_Config_Lines .= 'php_admin_flag register_globals ' . $PHP_Vsite->{"register_globals"} . "\n"; 
        }
        if ($PHP_Vsite->{"allow_url_fopen"} ne "") {
            $PHP_Config_Lines .= 'php_admin_flag allow_url_fopen ' . $PHP_Vsite->{"allow_url_fopen"} . "\n"; 
        }
        if ($PHP_Vsite->{"allow_url_include"} ne "") {
            $PHP_Config_Lines .= 'php_admin_flag allow_url_include ' . $PHP_Vsite->{"allow_url_include"} . "\n"; 
        }

        if ($PHP_Vsite->{"open_basedir"} ne "") {
            $PHP_Config_Lines .= 'php_admin_value open_basedir ' . $PHP_Vsite->{"open_basedir"} . "\n";
        }

        if ($PHP_Vsite->{"post_max_size"} ne "") {
            $PHP_Config_Lines .= 'php_admin_value post_max_size ' . $PHP_Vsite->{"post_max_size"} . "\n"; 
        }
        if ($PHP_Vsite->{"upload_max_filesize"} ne "") {
            $PHP_Config_Lines .= 'php_admin_value upload_max_filesize ' . $PHP_Vsite->{"upload_max_filesize"} . "\n"; 
        }
        if ($PHP_Vsite->{"max_execution_time"} ne "") {
            $PHP_Config_Lines .= 'php_admin_value max_execution_time ' . $PHP_Vsite->{"max_execution_time"} . "\n"; 
        }
        if ($PHP_Vsite->{"max_input_time"} ne "") {
            $PHP_Config_Lines .= 'php_admin_value max_input_time ' . $PHP_Vsite->{"max_input_time"} . "\n"; 
        }
        if ($PHP_Vsite->{"max_input_vars"} ne "") {
            $PHP_Config_Lines .= 'php_admin_value max_input_vars ' . $PHP_Vsite->{"max_input_vars"} . "\n"; 
        }
        if ($PHP_Vsite->{"memory_limit"} ne "") {
            $PHP_Config_Lines .= 'php_admin_value memory_limit ' . $PHP_Vsite->{"memory_limit"} . "\n"; 
        }

        # Email related:
        $PHP_Config_Lines .= 'php_admin_flag mail.add_x_header On' . "\n";
        $PHP_Config_Lines .= 'php_admin_value sendmail_path "/usr/sausalito/sbin/phpsendmail -t"' . "\n";
        $PHP_Config_Lines .= 'php_admin_value auto_prepend_file /usr/sausalito/configs/php/set_php_headers.php' . "\n";

        # Add vsite/php.d/* include related extras:
        $PHP_Config_Lines .= "# From $custom_php_include_dir/:\n";
        $PHP_Config_Lines .= $php_extra_cfg;
    }
    $PHP_Config_Lines .= '# END PHP SECTION.  DO NOT EDIT MARKS OR IN BETWEEN.';

    ######################################## End: PHP Vsite Config    ##########################################

    ######################################## Start: suPHP and PHP-FPM Handling  ################################

    # Handle custom php.ini for suPHP enabled sites:
    $basedir_vsite = $vsite->{"basedir"};
    $custom_php_ini_path = $vsite->{'basedir'} . "/wwwroot/php.ini";

    # Ensure the per-Vsite PHP temp and session directories exist BEFORE
    # any config referencing them is written (the suPHP php.ini below or
    # the FPM pool file further down). PHP does not create these dirs on
    # its own; a config pointing at a missing dir breaks uploads and
    # sessions. handle_fpm_pools re-checks and heals them idempotently.
    # Parent php/ is root:root 0755 (not siteAdmin-writable). Leaves
    # php/tmp and php/sessions belong to the pool user. See
    # ensure_vsite_php_runtime_dirs().
    $vsite_php_dir = $basedir_vsite . '/php';
    $vsite_php_tmp_dir = $vsite_php_dir . '/tmp';
    $vsite_php_sessions_dir = $vsite_php_dir . '/sessions';
    my $early_dir_uid = $vsite_php->{'prefered_siteAdmin'};
    if ($early_dir_uid eq "" || !user_exists($early_dir_uid)) {
        $early_dir_uid = 'apache';
    }
    my $early_dir_gid = $vsite->{"name"};
    unless (ensure_vsite_php_runtime_dirs($basedir_vsite, $early_dir_uid, $early_dir_gid)) {
        &debug_msg("WARNING: ensure_vsite_php_runtime_dirs failed for $basedir_vsite (early create)\n");
    }
    
    # If it exists, use the php.ini of the version of PHP specified:
    if ( -f $known_php_inis{$vsite_php->{'version'}}) {
        $php_ini = $known_php_inis{$vsite_php->{'version'}};
    }

    if ($vsite_php->{'suPHP_enabled'} == "1") {

        # If there is already a custom php.ini, delete it first:
        if (-f $custom_php_ini_path) {
            &debug_msg("Deleting old $custom_php_ini_path through php_vsite_handler.pl \n");
            system("/usr/bin/chattr -i $custom_php_ini_path");
            system("/bin/rm -f $custom_php_ini_path");
        }

        # Copy main php.ini (thirdparty one or from distribution) to vsite's basedir:
        system("/bin/cp $php_ini $custom_php_ini_path");
        system("/bin/chmod 644 $custom_php_ini_path");
        system("/bin/chown root:root $custom_php_ini_path");

        # Run a search and replace through Vsite php.ini to update it with the PHP
        # settings configured for this site:
        &debug_msg("Configuring $custom_php_ini_path through php_vsite_handler.pl, using $php_ini as template. \n");
        &edit_php_ini;

        # Protect Vsite php.ini against modification.
        # As it's root owned and 644, this may be a bit redundant:
        system("/usr/bin/chattr +i $custom_php_ini_path");
    }
    else {
        # suPHP disabled. Delete custom php.ini:
        if (-f $custom_php_ini_path) {
            system("/usr/bin/chattr -i $custom_php_ini_path");
            system("/bin/rm -f $custom_php_ini_path");
            &debug_msg("Deleting $custom_php_ini_path through php_vsite_handler.pl \n");
        }
    }

    #
    ### FPM Pool-Handling:
    #

    $php_fpm_socket_path = $vsite->{'basedir'} . '/wwwroot/' . $vsite->{"name"} . '.sock';
    if ($vsite_php->{'fpm_enabled'} == "1") {
        &handle_fpm_pools($php_fpm_socket_path);
    }
    else {
        &handle_fpm_pools($php_fpm_socket_path);
    }

    ######################################## End: suPHP and PHP-FPM Handling  ################################

    ######################################## Start: Web-Owner changes         ################################

    # Get current UID/GID of $vhost->{documentRoot}'s /web directory:
    if ( -d $vhost->{documentRoot}) {
        my ($dev,$ino,$mode,$nlink,$uid,$gid,$rdev,$size,$atime,$mtime,$ctime,$blksize,$blocks) = stat($vhost->{documentRoot});
        my ($uname) = getpwuid($uid);
        my ($gname) = getgrgid($gid);
        &debug_msg("Directory " . $vhost->{documentRoot} . " is owned by $uname:$gname \n");

        # Check if $vhost->{documentRoot} is owned by currently desired UID (and that the GID is correct) and if not,
        # then fix the bloody ownerships:
        if ($vsite_php->{prefered_siteAdmin}) {
            if (($vsite_php->{prefered_siteAdmin} ne $uname) || ($vsite->{name} ne $gname)) {

                # /web directory of the Vsite in question:
                $webdir = $vhost->{documentRoot};

                # Vsite basedir dir:
                $vsite_basedir = $vhost->{basedir};

                # New User of the Vsite:
                $new_owner = $vsite_php->{prefered_siteAdmin};

                # Group of the Vsite:
                $new_GID = $vsite->{name};

                &debug_msg("Web Owner: Currently: $uname:$gname - desired: $new_owner:$new_GID\n");

                # Chown this sites /web to the prefered UID and also re-set the GID while we're at it:
                &debug_msg("/bin/chown -R $new_owner:$new_GID $webdir\n");
                system("/bin/chown -R $new_owner:$new_GID $webdir");

                # suPHP will complain if wwwroot isn't owned by executor UID:
                &debug_msg("/bin/chown $new_owner:$new_GID $vsite_basedir/wwwroot\n");
                system("/bin/chown $new_owner:$new_GID $vsite_basedir/wwwroot");

                # Do NOT deviate $vsite_basedir (/home/.sites/<siteX> from root:root)!
                &debug_msg("/bin/chown root:root $vsite_basedir\n");
                system("/bin/chown root:root $vsite_basedir");

                # If we have subdomains under /vhosts, we need to chown them as well:
                if (-d "$vsite_basedir/vhosts") {
                    &debug_msg("/bin/chown -R $new_owner:$new_GID $vsite_basedir/vhosts\n");
                    system("/bin/chown -R $new_owner:$new_GID $vsite_basedir/vhosts");
                }

                # Per-Vsite PHP runtime tree. Parent php/ stays root-owned;
                # only leaf dirs (and their contents) follow the new
                # prefered_siteAdmin. Never chown -R the parent - that
                # re-opens the siteAdmin-writable parent LPE.
                if (-d "$vsite_basedir/php") {
                    # Only heal leaf contents when parent/leaf structure
                    # was hardened successfully. On helper failure do not
                    # chown/chmod leaves (parent may still be siteAdmin-owned).
                    if (ensure_vsite_php_runtime_dirs($vsite_basedir, $new_owner, $new_GID)) {
                        # Contents of leaves may still be owned by the previous
                        # pool user - fix those without touching the parent.
                        for my $leaf ("$vsite_basedir/php/tmp", "$vsite_basedir/php/sessions") {
                            my @lst = lstat($leaf);
                            next unless (@lst && -d _ && ! -l _);
                            if (system('/bin/chown', '-R', '--', "$new_owner:$new_GID", $leaf) != 0) {
                                &debug_msg("WARNING: chown -R $new_owner:$new_GID $leaf failed (exit $?)\n");
                            }
                        }
                        # Re-assert leaf modes after recursive chown:
                        if (-d "$vsite_basedir/php/tmp" && ! -l "$vsite_basedir/php/tmp") {
                            if (system('/bin/chmod', '1777', "$vsite_basedir/php/tmp") != 0) {
                                &debug_msg("WARNING: chmod 1777 $vsite_basedir/php/tmp failed (exit $?)\n");
                            }
                        }
                        if (-d "$vsite_basedir/php/sessions" && ! -l "$vsite_basedir/php/sessions") {
                            if (system('/bin/chmod', '0700', "$vsite_basedir/php/sessions") != 0) {
                                &debug_msg("WARNING: chmod 0700 $vsite_basedir/php/sessions failed (exit $?)\n");
                            }
                        }
                    } else {
                        &debug_msg("WARNING: ensure_vsite_php_runtime_dirs failed for $vsite_basedir (web-owner change) - skipping leaf content chown\n");
                    }
                }
            }
        }
    }

    ######################################## End: Web-Owner changes           ################################

    ######################################## Start: Handle WebScripting Cfg   ################################

    my $WebScripting_Config_Lines = "# BEGIN WebScripting SECTION.  DO NOT EDIT MARKS OR IN BETWEEN.\n";

    if ($cgi->{enabled}) {
        $WebScripting_Config_Lines .= "AddHandler cgi-wrapper .cgi\n";
        $WebScripting_Config_Lines .= "AddHandler cgi-wrapper .pl\n";       
    }

    if ($ssi->{enabled}) {
        $WebScripting_Config_Lines .= "AddHandler server-parsed .shtml\nAddType text/html .shtml\n";
    }

    # Get prefered_siteAdmin for ownerships:
    if ($vsite_php->{prefered_siteAdmin} ne "") {
        $prefered_siteAdmin = $vsite_php->{prefered_siteAdmin};
    }
    else {
        $prefered_siteAdmin = 'apache';
    }

    if (($redirect->{enabled}) && (($redirect->{type} eq "302") || ($redirect->{type} eq "permanent") || ($redirect->{type} eq "proxy")) && ($redirect->{target} ne "")) {
        if ($redirect->{type} eq "permanent") {
            $redirect->{type} = '301';
        }
        if ($redirect->{type} eq 'proxy') {
            $redirect_line = "RewriteOptions inherit\n";
            $redirect_line .= "ProxyRequests off\n";
            $redirect_line .= "SSLProxyEngine on\n";
            $redirect_line .= "SSLProxyCheckPeerName off\n";
            $redirect_line .= "SSLProxyCheckPeerCN off\n";
            $redirect_line .= "<Location />\n";
            # ProxyPreserveHost must be set inside <Location> to override the
            # global <Proxy *> ProxyPreserveHost On from z-push.conf, which
            # sets it at the worker level and takes precedence over vhost-level
            # settings. Without this, the proxy sends the Vsite's FQDN as the
            # Host header to the backend, which typically doesn't recognise it
            # and returns a default page instead of the proxied content.
            $redirect_line .= "    ProxyPreserveHost off\n";
            $redirect_line .= "    ProxyPass " . $redirect->{target} . "\n";
            $redirect_line .= "    ProxyPassReverse " . $redirect->{target} . "\n";
            (my $https_target = $redirect->{target}) =~ s/^http:/https:/;
            $redirect_line .= "    ProxyPassReverse " . $https_target . "\n";
            $redirect_line .= "    Require all granted\n";
            $redirect_line .= "    DirectoryIndex disabled\n";
            $redirect_line .= "</Location>\n";
        }
        else {
            $redirect_line = "RewriteOptions inherit\n";
            $redirect_line .= "### START REDIRECT ###\n";
            $redirect_line .= 'RewriteRule ^(.*)$ ' . $redirect->{target} . ' [DPI,L,R=' . $redirect->{type} . "]\n";
            $redirect_line .= "### END REDIRECT ###\n";
        }
    }
    else {
        $redirect_line = "RewriteOptions inherit\n";
    }

    if ($vsite_php->{enabled}) {

                if ((!$vsite_php->{suPHP_enabled}) && (!$vsite_php->{fpm_enabled})) {
                    # Fallback:
                    # If PHP is enabled, but neither suPHP or FPM are used? Then this is a wrong setting from a 5209R or 5210R import.
                    # We make sure that 'mod_ruid_enabled' is set to '0' (in case it is not) and default to PHP-FPM:
                    $vsite_php->{mod_ruid_enabled} = '0';
                    $vsite_php->{fpm_enabled} = '1';
                }

                # Handle suPHP:
                if ($vsite_php->{suPHP_enabled}) {
                    # Handle suPHP:

                    &debug_msg("suPHP: I should be using $php_handlers{$vsite_php->{version}} for this.\n");

                    $WebScripting_Config_Lines .= "<IfModule mod_suphp.c>\n";
                    $WebScripting_Config_Lines .= "    suPHP_Engine on\n";
                    $WebScripting_Config_Lines .= "    suPHP_UserGroup $prefered_siteAdmin $vsite->{name}\n";
                    $WebScripting_Config_Lines .= "    AddType application/" . $php_handlers{$vsite_php->{version}} . " .php\n";
                    $WebScripting_Config_Lines .= "    AddHandler " . $php_handlers{$vsite_php->{version}} . " .php .php5 .php4 .php3 .phtml\n";
                    $WebScripting_Config_Lines .= "    suPHP_AddHandler " . $php_handlers{$vsite_php->{version}} . "\n";
                    $WebScripting_Config_Lines .= "    suPHP_ConfigPath $vsite->{basedir}/wwwroot/\n";
                    $WebScripting_Config_Lines .= "</IfModule>\n";
                }
                # Handle mod_ruid2:
                elsif ($vsite_php->{mod_ruid_enabled}) {
                    $WebScripting_Config_Lines .= "<FilesMatch \\.php\$>\n";
                    $WebScripting_Config_Lines .= "    SetHandler application/x-httpd-php\n";
                    $WebScripting_Config_Lines .= "</FilesMatch>\n";
                    $WebScripting_Config_Lines .= "<IfModule mod_ruid2.c>\n";
                    $WebScripting_Config_Lines .= "     RMode config\n";
                    $WebScripting_Config_Lines .= "     RUidGid $prefered_siteAdmin $vsite->{name}\n";
                    $WebScripting_Config_Lines .= "</IfModule>\n";
                }
                # Handle FPM/FastCGI:
                elsif ($vsite_php->{fpm_enabled}) {
                        # Join the config together - and take the possibility into account that the documentRoot might be different than usual:
                        # Define default:
                        $normal_docroot = $vhost->{'documentRoot'} . "/wwwroot/web";
                        if ($vhost->{'documentRoot'} ne $normal_docroot) {
                            $VsiteDocRoot = $vhost->{'documentRoot'} . "/";
                        }
                        else {
                            $VsiteDocRoot = $vsite->{basedir} . "/wwwroot/";
                        }
                        # Replace double slash with single slash:
                        $VsiteDocRoot =~ s/\/\//\//g;

                        # Use the new method that uses proxy and Sethandler in a way that .htaccess auth still work:
                        $WebScripting_Config_Lines .= "<Proxy \"unix:" . $php_fpm_socket_path . "|fcgi://localhost\" retry=0>\n";
                        $WebScripting_Config_Lines .= "    ProxySet connectiontimeout=5 timeout=7200\n";
                        $WebScripting_Config_Lines .= "</Proxy>\n";
                        $WebScripting_Config_Lines .= "<If \"\%{REQUEST_FILENAME} =~ /\\.php\$/ && -f \%{REQUEST_FILENAME}\">\n";
                        $WebScripting_Config_Lines .= "    SetEnvIfNoCase ^Authorization\$ \"(.+)\" HTTP_AUTHORIZATION=\$1\n";
                        $WebScripting_Config_Lines .= "    Sethandler proxy:unix:" . $php_fpm_socket_path . "|fcgi://localhost\n";
                        $WebScripting_Config_Lines .= "</If>\n";
                }
                # Handle 'regular' PHP via DSO:
                else {
                    $WebScripting_Config_Lines .= "<FilesMatch \\.php\$>\n";
                    $WebScripting_Config_Lines .= "    SetHandler application/x-httpd-php\n";
                    $WebScripting_Config_Lines .= "</FilesMatch>\n";
                } 
    }
    $WebScripting_Config_Lines .= '# END WebScripting SECTION.  DO NOT EDIT MARKS OR IN BETWEEN.';

    ######################################## End: Handle WebScripting Cfg   ################################

    ######################################## Start: Java Config lines       ################################

    my $Java_Config_Lines = '';
    if ($java->{enabled} eq "1") {
        $Java_Config_Lines .= "# BEGIN JSP SECTION.  DO NOT EDIT MARKS OR IN BETWEEN.\n";
        # $Java_Config_Lines .= "JkMount /* ajp13\n";
        $Java_Config_Lines .= "JkMount /*.jsp ajp13\n";
        $Java_Config_Lines .= "JkMount /servlet/* ajp13\n";
        $Java_Config_Lines .= '# END JSP SECTION.  DO NOT EDIT MARKS OR IN BETWEEN.';
    }

    ######################################## End: Java Config lines         ################################

    #
    ### Start Editing Vhost container:
    #

    &debug_msg("Editing Vhost container for $vhost->{fqdn} and using Port $httpPort\n");

    if (!$vhost->{serverAdmin}) {
        $vhost->{serverAdmin} = 'admin';
    }

    # Assemble VirtualHost HTTP/HTTPS IP Address lines and IP related Rewrite-Conditions:
    my $http_ipline = '';
    my $https_ipline = '';
    my $ip_rewrite_cond_http = '';
    my $ip_rewrite_cond_https = '';
    if (($vhost->{ipaddr} ne "") && ($vhost->{ipaddrIPv6} ne "")) {
        # Dual stack:
        $http_ipline = $vhost->{ipaddr} . ':' . $httpPort . ' [' . $vhost->{ipaddrIPv6} . ']:' . $httpPort;
        $https_ipline = $vhost->{ipaddr} . ':' . $sslPort . ' [' . $vhost->{ipaddrIPv6} . ']:' . $sslPort;
        $ip_rewrite_cond_http .= 'RewriteCond %{HTTP_HOST}                !^' . $vhost->{ipaddr} . '(:' . $httpPort . ')?$' . "\n";
        $ip_rewrite_cond_http .= 'RewriteCond %{HTTP_HOST}                !^\[' . $vhost->{ipaddrIPv6} . '\](:' . $httpPort . ')?$';

        $ip_rewrite_cond_https .= 'RewriteCond %{HTTP_HOST}                !^' . $vhost->{ipaddr} . '(:' . $sslPort . ')?$' . "\n";
        $ip_rewrite_cond_https .= 'RewriteCond %{HTTP_HOST}                !^\[' . $vhost->{ipaddrIPv6} . '\](:' . $sslPort . ')?$';
    }
    elsif (($vhost->{ipaddr} eq "") && ($vhost->{ipaddrIPv6} ne "")) {
        # IPv6 only:
        $http_ipline = '[' . $vhost->{ipaddrIPv6} . ']:' . $httpPort;
        $https_ipline = '[' . $vhost->{ipaddrIPv6} . ']:' . $sslPort;
        $ip_rewrite_cond_http .= 'RewriteCond %{HTTP_HOST}                !^\[' . $vhost->{ipaddrIPv6} . '\](:' . $httpPort . ')?$';
        $ip_rewrite_cond_https .= 'RewriteCond %{HTTP_HOST}                !^\[' . $vhost->{ipaddrIPv6} . '\](:' . $sslPort . ')?$';
    }
    else {
        # IPv4 only (default):
        $http_ipline = $vhost->{ipaddr} . ':' . $httpPort;
        $https_ipline = $vhost->{ipaddr} . ':' . $sslPort;
        $ip_rewrite_cond_http .= 'RewriteCond %{HTTP_HOST}                !^' . $vhost->{ipaddr} . '(:' . $httpPort . ')?$';
        $ip_rewrite_cond_https .= 'RewriteCond %{HTTP_HOST}                !^' . $vhost->{ipaddr} . '(:' . $sslPort . ')?$';
    }

# Nginx SSL proxy talks HTTP/1.1 to Apache on port 80. Offering h2 there
# makes Apache send Upgrade: h2, which Nginx forwards into HTTP/2 (Safari).
# Native Apache (no proxy) keeps HTTP/2 on the cleartext vhost as well.
my $http_protocols = 'Protocols h2 http/1.1';
if ($Nginx->{enabled} eq '1') {
    $http_protocols = 'Protocols http/1.1';
}

my $apache_forwarded_for = '';
if ($Nginx->{enabled} eq '1') {
    # Trust X-Real-IP only from nginx hop (loopback and this vhost's addresses).
    # Do not trust client-supplied X-Forwarded-For chains (fail2ban / IP spoof).
    $apache_forwarded_for .= "RemoteIPHeader X-Real-IP\n";
    $apache_forwarded_for .= "RemoteIPInternalProxy 127.0.0.1\n";
    $apache_forwarded_for .= "RemoteIPInternalProxy ::1\n";
    if ($vhost->{ipaddr} ne "") {
        $apache_forwarded_for .= "RemoteIPInternalProxy $vhost->{ipaddr}\n";
    }
    if ($vhost->{ipaddrIPv6} ne "") {
        $apache_forwarded_for .= "RemoteIPInternalProxy $vhost->{ipaddrIPv6}\n";
    }
}

# Force HTTP connection to HTTPS:
if (($vhost_ssl->{enabled} eq '1') && ($vhost_ssl->{'Force_HTTPS'} eq '1')) {
    if ($Nginx->{enabled} ne '1') {
        # Nginx is NOT enabled:
        &debug_msg("Force_SSL is on\n");
        $Force_SSL_Line = 'RewriteCond %{HTTPS} off' . "\n";
        $Force_SSL_Line .= 'RewriteRule ^(.*)$ https://%{HTTP_HOST}%{REQUEST_URI} [L,R=301]' . "\n";
    }
    else {
        # Nginx is enabled. Therefore we need to make sure not to enter a forwarding loop by checking 'X-Forwarded-Proto':
        &debug_msg("Force_SSL is on, using Nginx provisions\n");
        $Force_SSL_Line = 'RewriteCond %{HTTP:X-Forwarded-Proto} !https' . "\n";
        $Force_SSL_Line .= 'RewriteRule ^(.*)$ https://%{HTTP_HOST}%{REQUEST_URI} [L,R=301]' . "\n";
    }
}
else {
    &debug_msg("Force_SSL is off\n");
    $Force_SSL_Line = '';
}

    my $vhost_conf =<<END;
# owned by VirtualHost
#NameVirtualHost $http_ipline
#
#### PLEASE NOTE:
#
# Do not edit this file. Anything in this file will be overwritten by the GUI.
# Put your custom additions into $include_file instead!
#
# ServerRoot needs to be set. Otherwise all the vhosts 
# need to go in httpd.conf, which could get very large 
# since there could be thousands of vhosts:
ServerRoot $Base::Httpd::server_root

<VirtualHost $http_ipline>
$http_protocols
ServerName $vhost->{fqdn}
$ServerAlias
ServerAdmin $vhost->{serverAdmin}
DocumentRoot $vhost->{documentRoot}
ErrorDocument 401 /error/401-authorization.html
ErrorDocument 403 /error/403-forbidden.html
ErrorDocument 404 /error/404-file-not-found.html
ErrorDocument 500 /error/500-internal-server-error.html
RewriteEngine on
$ip_rewrite_cond_http
RewriteCond %{HTTP_HOST}                !^$vhost->{fqdn}(:$httpPort)?\$ [NC]
$aliasRewrite
RewriteRule ^/(.*)                      http://$vhost->{fqdn}/\$1 [L,R=301]
$redirect_line
$Force_SSL_Line
$conf_userwebs
$logging_line
$PHP_Config_Lines
$WebScripting_Config_Lines
$Java_Config_Lines
$apache_forwarded_for
Include $include_file
</VirtualHost>
END

    # write SSL config
    my $cafile;
    &debug_msg("SSL <VirtualHost>: \$vhost_ssl->{enabled}: $vhost_ssl->{enabled} - \$vhost_ssl->{expires}: $vhost_ssl->{expires}\n");
    if (($vhost_ssl->{enabled} eq "1") && (-f "$vhost->{basedir}/wwwroot/certs/certificate") && (-f "$vhost->{basedir}/wwwroot/certs/key") && ($Nginx->{enabled} ne '1')) {
        &debug_msg("SSL <VirtualHost>: Condition #1: TRUE\n");
        if (-f "$vhost->{basedir}/wwwroot/certs/ca-certs") {
            $cafile = "SSLCACertificateFile $vhost->{basedir}/wwwroot/certs/ca-certs";
            &debug_msg("SSL <VirtualHost>: Condition #2: TRUE\n");
        }

        $vhost_conf .=<<END;

#NameVirtualHost $https_ipline
<VirtualHost $https_ipline>
Protocols h2 http/1.1
SSLengine on
SSLCompression off
# bx-httpd-tls-modern — shared SoT (base-apache-glue)
Include /usr/share/blueonyx/crypto/bx-httpd-tls-modern.conf
$HSTS_line
$cafile
SSLCertificateFile $vhost->{basedir}/wwwroot/certs/certificate
SSLCertificateKeyFile $vhost->{basedir}/wwwroot/certs/key
ServerName $vhost->{fqdn}
$ServerAlias
ServerAdmin $vhost->{serverAdmin}
DocumentRoot $vhost->{documentRoot}
ErrorDocument 401 /error/401-authorization.html
ErrorDocument 403 /error/403-forbidden.html
ErrorDocument 404 /error/404-file-not-found.html
ErrorDocument 500 /error/500-internal-server-error.html
RewriteEngine on
$ip_rewrite_cond_https
RewriteCond %{HTTP_HOST}                !^$vhost->{fqdn}(:$sslPort)?\$ [NC]
$aliasRewriteSSL
RewriteRule ^/(.*)                      https://$vhost->{fqdn}/\$1 [L,R=301]
$redirect_line
$conf_userwebs
$logging_line
$PHP_Config_Lines
$WebScripting_Config_Lines
$Java_Config_Lines
Include $include_file
</VirtualHost>
END
    }

    #
    # Updated: 2018-08-19 by mstauber as per '[BlueOnyx:21390] Re: Apache Webserver SSLCipherSuite - request':
    #
    # As we now have TLSv1.3 available on CentOS 8 we're using that with TLSv1.2 as fallback. And disable
    # anything that's older.
    # 
    # For securing HTTPS we want to achieve the following:
    # - Do not use weak or comprimised ciphers: OK (as best as possible)
    # - Use Strict Transport Security (HSTS): OK, but make it optional, as it can be a pain in the ass.
    # - Support Forward Secrecy (PFS) for as many browsers as possible: OK, but fail for Internet Explorer.
    # - Use Groups with hybrid PQ first (X25519MLKEM768) then classical curves
    #   (X25519, secp521r1, secp384r1, prime256v1). OpenSSL 3.5+; "Curves" alone
    #   was classical-only and blocked hybrid KEM negotiation.
    #
    # If ECDHE is not available for a browser, then we fall back to DH 4096 bit or at the worst to DH 4096,
    # which allow Forward Secrecy. It's the next best thing below ECDHE.
    #
    # Ciphers: RC4 and other weak ciphers have been disabled.
    #
    # As we now support SNI, some browsers or Robots are left out as far as HTTPS is concerned. 
    #
    # Which is not really our problem. We're not sacrificing our security for fuckers that haven't
    # heard the shot yet and who can't be assed to use a more recent OS.
    #

    # append line marking the end of the section specifically owned by the VirtualHost
    my $end_mark = "# end of VirtualHost owned section\n";
    $vhost_conf .= $end_mark;

    my $conf_printed = 0;

    while (<$in>)
    {
        if (!$conf_printed && /^$end_mark$/)
        {
            print $out $vhost_conf;
            &debug_msg("Done1: Editing Vhost container for $vhost->{fqdn} and using Port $httpPort\n");
            $conf_printed = 1;
        }
        elsif ($conf_printed)
        {
            # print out information entered by other objects
            print $out $_;
            &debug_msg("Done2: Editing Vhost container for $vhost->{fqdn} and using Port $httpPort\n");
        }
    }

    if (!$conf_printed)
    {
        print $out $vhost_conf;
    }

    #
    ### Handle Nginx SSL-Proxy Vhost config files:
    #

    $nginx_vhosts_file = '/etc/nginx/vsites/' . $vsite->{"name"};

    $server_name = $vhost->{fqdn};
    if ($nginx_ServerAlias ne '') {
        $server_name .= ' ' . $nginx_ServerAlias;
        chomp($server_name);
    }

    my $cafile;
    &debug_msg("SSL <Nginx-Vhost>: \$vhost_ssl->{enabled}: $vhost_ssl->{enabled} - \$vhost_ssl->{expires}: $vhost_ssl->{expires}\n");
    if (($vhost_ssl->{enabled} eq "1") && (-f "$vhost->{basedir}/wwwroot/certs/certificate") && (-f "$vhost->{basedir}/wwwroot/certs/key")) {
        &debug_msg("SSL <Nginx-Vhost>: Condition #1: TRUE\n");

        $combined_cert = $vhost->{basedir} . '/wwwroot/certs/nginx_cert_ca_combined';
        $the_ca_cert = $vhost->{basedir} . '/wwwroot/certs/ca-certs';
        $the_cert = $vhost->{basedir} . '/wwwroot/certs/certificate';
        $the_blank = $vhost->{basedir} . '/wwwroot/certs/blank.txt';

        if (! -f $the_blank) {
            system("echo \"\" > $the_blank");
            system("chmod 640 $the_blank");
        }

        if ((-f $the_ca_cert) && (-f $the_cert)) {
            system("cat $the_cert $the_blank $the_ca_cert > $combined_cert");
            system("chmod 640 $combined_cert");
        }
        elsif ((! -f $the_ca_cert) && (-f $the_cert)) {
            # We have no intermediate.
            system("cat $the_cert > $combined_cert");
            system("chmod 640 $combined_cert");
        }
        if (! -f $combined_cert) {
            # If we still have noting, we go bare:
            system("touch $combined_cert");
            system("chmod 640 $combined_cert");
        }

        #
        ### Start: Nginx Vsite HSTS:
        #

        $includeSubDomains = '';
        if ($NginxVsite->{include_subdomains} eq "1") {
            $includeSubDomains = ' includeSubDomains';
        }
        
        if ($NginxVsite->{HSTS} eq "1") {
            $Nginx_HSTS = 'add_header Strict-Transport-Security "max-age=' . $NginxVsite->{max_age} . ';' . $includeSubDomains . '" always;' . "\n";
            $Nginx_HSTS .= '      include /etc/nginx/headers.d/security.conf;' . "\n";
        }
        else {
            $Nginx_HSTS = '';
        }

        #
        ### End: Nginx Vsite HSTS:
        #

        $nginx_vhost_conf .=<<END;
# Do NOT edit this file. The GUI will replace this file on edits.
server {

    listen              [::]:443 ssl;
    listen              443 ssl;
    http2 on;
    server_name         $server_name;

    include /etc/nginx/headers.d/*.conf;

    ssl_certificate         $combined_cert;
    ssl_certificate_key     $vhost->{basedir}/wwwroot/certs/key;
    ssl_trusted_certificate $combined_cert;

    # Insert external protocols and chiffres for SSL:
    include /etc/nginx/ssl_proto_chiffres.conf;

    # Insert external SSL Session cfg, resolver and OSCP-Stapling:
    include /etc/nginx/ssl_defaults.conf;

    $logging_line_nginx

    error_page 502 /502-bad-gateway.html;
    location = /502-bad-gateway.html {
        internal;
        root  /var/www/html/error/;
    }

    # Special provisions for /libImage/ for error page gfx:
    location ~ ^/libImage/*.*\$ {
        root   /usr/sausalito/ui/web/;
    }

    location / {
      $Nginx_HSTS
      proxy_http_version   1.1;
      proxy_set_header     Connection "";
      proxy_set_header     Host \$host;
      proxy_set_header     X-Real-IP \$remote_addr;
      proxy_set_header     X-Forwarded-For \$remote_addr;
      proxy_set_header     X-Forwarded-Proto \$scheme;
      proxy_pass           http://$vhost->{fqdn}:80/;
      proxy_read_timeout   360;

      client_max_body_size $PHP_Vsite->{"upload_max_filesize"};

    }
}
END

        # Edit the Nginx-Vhost file:
        if(!Sauce::Util::editfile($nginx_vhosts_file, *nginx_printer)) {
            &debug_msg("Failed to edit $nginx_vhosts_file through virtual_host.pl \n");
            $cce->bye('FAIL', '[[base-nginx.cantEditCfg]]');
            exit(1);
        }
        else {
            &debug_msg("Editing $nginx_vhosts_file through virtual_host.pl - DONE \n");
            system("/usr/bin/chmod 644 $nginx_vhosts_file");
        }
    }
    else {
        # Delete /etc/nginx/vsites/<vsite>
        if (-f $nginx_vhosts_file) {
            &debug_msg("Deleting $nginx_vhosts_file as SSL is either turned off or the certificate files are missing.\n");
            system("rm -f $nginx_vhosts_file");
        }
    }
    return 1;
}

#
### Subroutines:
#

sub _php_d_parse_line {
    my ($line) = @_;
    return undef unless defined $line;
    return undef if $line =~ /^\s*[#;]/;
    return undef unless $line =~ /^\s*(php_(?:admin_)?(?:value|flag))\s+(\S+)\s+(.+?)\s*$/;
    my ($op, $flag, $value) = ($1, $2, $3);
    return undef unless $flag =~ /^[A-Za-z0-9_.]+$/;
    $value =~ s/\s+[;#].*$//;
    $value =~ s/^\s+|\s+$//g;
    return undef if $value eq '' || $value =~ /[\r\n]/;
    return join('|', $op, $flag, $value);
}

sub _fpm_php_allowlisted {
    my ($key) = @_;
    return 0 unless defined $key;
    return ($key =~ /^(?:memory_limit|post_max_size|upload_max_filesize|max_execution_time|max_input_time|max_input_vars|allow_url_fopen|allow_url_include)$/) ? 1 : 0;
}

# Finite sizes only. Unlimited sentinels are handled by _php_unlimited.
sub _php_bytes {
    my ($value) = @_;
    return undef unless defined $value;
    $value =~ s/^\s+|\s+$//g;
    return undef if $value eq '' || $value eq '-1';
    return undef unless $value =~ /^(\d+)([KMGT]?)$/i;
    my ($number, $unit) = ($1, uc($2));
    my %multiplier = (
        '' => 1,
        K  => 1024,
        M  => 1024 * 1024,
        G  => 1024 * 1024 * 1024,
        T  => 1024 * 1024 * 1024 * 1024,
    );
    return $number * $multiplier{$unit};
}

sub _php_unlimited {
    my ($key, $value) = @_;
    return 0 unless defined $key && defined $value;
    $value =~ s/^\s+|\s+$//g;
    return 1 if $key eq 'memory_limit' && $value eq '-1';
    return 1 if $key eq 'max_execution_time' && $value eq '0';
    return 1 if $key eq 'max_input_time' && ($value eq '0' || $value eq '-1');
    return 1 if ($key eq 'post_max_size' || $key eq 'upload_max_filesize') && $value eq '0';
    return 0;
}

sub _php_flag_on {
    my ($value) = @_;
    return 0 unless defined $value;
    return ($value =~ /^(?:on|1|true|yes)$/i) ? 1 : 0;
}

# Highest php.d value per allowlisted key, and only when it loosens the
# PHPVsite baseline. The returned hash is what the FPM pool emits instead
# of the baseline. It is never written back to CODB.
sub _fpm_php_loosen {
    my ($records, $baseline) = @_;
    my %numeric = map {; $_ => 1 } qw(memory_limit post_max_size upload_max_filesize max_execution_time max_input_time max_input_vars);
    my %flag = map {; $_ => 1 } qw(allow_url_fopen allow_url_include);
    my (%best_num, %best_flag);
    $baseline ||= {};

    foreach my $record (@{$records || []}) {
        my ($op, $key, $val) = split(/\|/, $record, 3);
        next unless defined $op && $op =~ /^php_(?:admin_)?(?:value|flag)$/;
        next unless defined $key && defined $val && $val ne '';

        if ($numeric{$key}) {
            if (_php_unlimited($key, $val)) {
                $best_num{$key} = { value => $val, unlim => 1 };
                next;
            }
            my $bytes = _php_bytes($val);
            next unless defined $bytes;
            next if $key eq 'max_input_vars' && ($bytes <= 0 || $val !~ /^\d+$/);
            next if $best_num{$key} && $best_num{$key}{unlim};
            if (!$best_num{$key} || $bytes > $best_num{$key}{bytes}) {
                $best_num{$key} = { bytes => $bytes, value => $val, unlim => 0 };
            }
        }
        elsif ($flag{$key} && _php_flag_on($val)) {
            $best_flag{$key} = 'On';
        }
    }

    my %out;
    foreach my $key (keys %best_num) {
        my $base = defined $baseline->{$key} ? $baseline->{$key} : '';
        $base =~ s/^\s+|\s+$//g;
        next if _php_unlimited($key, $base);
        if ($best_num{$key}{unlim}) {
            $out{$key} = $best_num{$key}{value};
            next;
        }
        my $base_bytes = _php_bytes($base);
        if (!defined $base_bytes || $base eq '') {
            $out{$key} = $best_num{$key}{value};
            next;
        }
        if ($best_num{$key}{bytes} > $base_bytes) {
            $out{$key} = $best_num{$key}{value};
        }
    }
    foreach my $key (keys %best_flag) {
        my $base = defined $baseline->{$key} ? $baseline->{$key} : '';
        $base =~ s/^\s+|\s+$//g;
        $out{$key} = 'On' if $base eq '' || $base =~ /^off$/i;
    }

    # A raised upload_max_filesize still fails when post_max_size is smaller.
    # Only adjust post when php.d touched one of the two. Do not rewrite an
    # untouched GUI pair.
    if (exists $out{upload_max_filesize} || exists $out{post_max_size}) {
        my $up = exists $out{upload_max_filesize} ? $out{upload_max_filesize} : $baseline->{upload_max_filesize};
        my $post = exists $out{post_max_size} ? $out{post_max_size} : $baseline->{post_max_size};
        if (_php_unlimited('upload_max_filesize', $up) && !_php_unlimited('post_max_size', $post)) {
            $out{post_max_size} = $up;
        }
        else {
            my ($up_b, $post_b) = (_php_bytes($up), _php_bytes($post));
            if (defined $up_b && defined $post_b && $up_b > $post_b) {
                $out{post_max_size} = $up;
            }
        }
    }
    return \%out;
}

sub _fpm_admin_line {
    my ($kind, $key, $baseline) = @_;
    my $value = $baseline;
    if (ref($fpm_php_loosen) eq 'HASH' && exists $fpm_php_loosen->{$key}) {
        $value = $fpm_php_loosen->{$key};
    }
    return '' if !defined $value || $value eq '';
    return 'php_admin_' . $kind . '[' . $key . '] = ' . $value . "\n";
}

sub debug_msg {
    if ($DEBUG) {
        my $msg = shift;
        setlogsock('unix');
        openlog($0,'','user');
        syslog('info', "$ARGV[0]: $msg");
        closelog;
    }
}

sub pool_printer {
    ($in, $out) = @_;
    print $out $pool_conf;
    return 1;
}

sub in_array {
     my ($arr,$search_for) = @_;
     my %items = map {$_ => 1} @$arr; # create a hash out of the array values
     return (exists($items{$search_for}))?1:0;
 }

sub thirdparty_check {
    # Check for presence of third party config file:
    $php_ini = $known_php_inis{$seen_php_versions{$platform}};
    &debug_msg("Using php.ini $php_ini " . " for platform " . $seen_php_versions{$platform} . " - Platform: $platform" . "\n");
}

sub open_basedir_handling {

    # Sense check:
    if (($PHP_server->{'allow_open_basedir_off'} eq '0') && ($PHP_Vsite->{'allow_open_basedir_off'} eq '1')) {
        # Server settings don't allow Vsite to have 'allow_open_basedir_off' enabled:
        $PHP_Vsite->{'allow_open_basedir_off'} = '0';
    }

    if (($PHP_server->{'allow_open_basedir_off'} eq '1') && ($PHP_Vsite->{'allow_open_basedir_off'} eq '1')) {
        #
        ### Set 'open_basedir' to 'none' to turn it off for this Vsite:
        #
        $PHP_Vsite->{'open_basedir'} = 'none';
    }
    else {
        #
        ### Default BlueOnyx 'open_basedir' handling:
        #

        # Get 'open_basedir' settings for this Vsite:
        @vsite_php_settings_temporary = split(":", $PHP_Vsite->{"open_basedir"});

        # PEAR speciality:
        &debug_msg("PEAR path should be: " . $phpPEARpath{$vsite_php->{"version"}} . " for PHP version " . $vsite_php->{"version"} . " \n");

        # Remove all known PEAR path additions (to add the right one later):
        for $thisPEAR (keys %phpPEARpath) {
            if (in_array(\@vsite_php_settings_temporary, $phpPEARpath{$thisPEAR})) {
                &debug_msg("PEAR: Removing $phpPEARpath{$thisPEAR} \n");
                @vsite_php_settings_temporary = grep { $_ != $phpPEARpath{$thisPEAR} } @vsite_php_settings_temporary;
            }
        }

        # Get 'open_basedir' settings for the entire server:
        @my_server_php_settings_temp = split(":", $PHP_server->{'open_basedir'});
        # Merge them:
        @vsite_php_settings_temp_joined = (@vsite_php_settings_temporary, @my_server_php_settings_temp);

        # For debugging:
        &debug_msg("Server settings for 'open_basedir': " . $PHP_server->{'open_basedir'} . "\n");
        &debug_msg("User additions for 'open_basedir' : " . $PHP_Vsite->{'open_basedir'} . "\n");

        # Remove duplicates from merged array:
        %obd_helper = map { $_ => 1 } @vsite_php_settings_temp_joined;
        @vsite_php_settings_temp = keys %obd_helper;

        # We need to remove any site path references from open_basedir, because they could be from the wrong site,
        # like during a cmuImport, when it inherited the path it had on the server it was exported from.
        foreach $entry (@vsite_php_settings_temp) {
            $entry =~ s/\/home\/.sites\/(.*)\/(.*)\///;
            if ($entry) {
                push(@vsite_php_settings_new, $entry);
                &debug_msg("Pushing $entry \n");
            }
            else {
                &debug_msg("Not pushing $entry \n");
            }
        }

        # Check if the given PEAR directory is actually there:
        if (-d $phpPEARpath{$vsite_php->{"version"}}) {
            $pear_path = $phpPEARpath{$vsite_php->{"version"}};
            &debug_msg("PEAR additions for 'open_basedir' : $pear_path \n");

            # Check if we have that already included in 'open_basedir' (we shouldn't):
            if (!in_array(\@vsite_php_settings_new, $pear_path)) {
                # Not in yet? Add it:
                push @vsite_php_settings_new, $pear_path;
            }
        }

        # Assemble the output:
        $PHP_Vsite->{"open_basedir"} = join(":", @vsite_php_settings_new);

        # At this point we add the Vsite's basedir:
        $PHP_Vsite->{"open_basedir"} = $PHP_Vsite->{"open_basedir"} . ':' . $vsite->{"basedir"} . '/'; 

        # Make sure that the path to the prepend file directory is allowed, too:
        unless ($PHP_Vsite->{"open_basedir"} =~ m/\/usr\/sausalito\/configs\/php\//) {
            &debug_msg("Adding prepend file directory to open_basedir through php_vsite_handler.pl \n");
            $PHP_Vsite->{"open_basedir"} = $PHP_Vsite->{"open_basedir"} . ':/usr/sausalito/configs/php/';
        }
    }

    # More debugging output:
    &debug_msg("Open Basedir is now set to: $PHP_Vsite->{'open_basedir'} \n");
}

sub edit_php_ini {

    if ($PHP_Vsite->{'version'} ne "PHP53") {
        &debug_msg("PHP version is $PHP_Vsite->{'version'} - turning 'register_globals' off.\n");
        $PHP_Vsite->{"register_globals"} = "Off";
    }
    else {
        &debug_msg("Keeping 'register_globals' as it is as we're using: " . $PHP_Vsite->{'version'} . "\n");
    }

    if ($legacy_php == "0") {
        # Build output hash for PHP-5.3 or newer:
        $vsite_php_settings_writeoff = { 
                'register_globals' => $PHP_Vsite->{"register_globals"}, 
                'allow_url_fopen' => $PHP_Vsite->{"allow_url_fopen"}, 
                'allow_url_include' => $PHP_Vsite->{"allow_url_include"}, 
                'disable_classes' => $PHP_Vsite->{"disable_classes"}, 
                'disable_functions' => $PHP_Vsite->{"disable_functions"}, 
                'open_basedir' => $PHP_Vsite->{"open_basedir"}, 
                'post_max_size' => $PHP_Vsite->{"post_max_size"}, 
                'upload_max_filesize' => $PHP_Vsite->{"upload_max_filesize"},
                'max_execution_time' => $PHP_Vsite->{"max_execution_time"}, 
                'max_input_time' => $PHP_Vsite->{"max_input_time"}, 
                'max_input_vars' => $PHP_Vsite->{"max_input_vars"}, 
                'memory_limit' => $PHP_Vsite->{"memory_limit"},
                'mail.add_x_header' => 'On',
                'sendmail_path' => '/usr/sausalito/sbin/phpsendmail -t',
                'auto_prepend_file' => '/usr/sausalito/configs/php/set_php_headers.php',
                # Per-Vsite temp and session directories (see handle_fpm_pools;
                # handle_fpm_pools creates them regardless of whether FPM or
                # suPHP serves this Vsite):
                'sys_temp_dir' => $basedir_vsite . '/php/tmp',
                'upload_tmp_dir' => $basedir_vsite . '/php/tmp',
                'session.save_path' => $basedir_vsite . '/php/sessions',
                'date.timezone' => "'" . $timezone . "'",
                'mysql.default_socket' => '/var/lib/mysql/mysql.sock',
                'mysqli.default_socket' => '/var/lib/mysql/mysql.sock',
                'pdo_mysql.default_socket' => '/var/lib/mysql/mysql.sock'
        };
    }
    else {
        # Build output hash for and older PHP:
        $vsite_php_settings_writeoff = { 
                'safe_mode' => $PHP_Vsite->{"safe_mode"}, 
                'safe_mode_allowed_env_vars' => $PHP_Vsite->{"safe_mode_allowed_env_vars"}, 
                'safe_mode_exec_dir' => $PHP_Vsite->{"safe_mode_exec_dir"}, 
                'safe_mode_gid' => $PHP_Vsite->{"safe_mode_gid"}, 
                'safe_mode_include_dir' => $PHP_Vsite->{"safe_mode_include_dir"}, 
                'safe_mode_protected_env_vars' => $PHP_Vsite->{"safe_mode_protected_env_vars"},
                'register_globals' => $PHP_Vsite->{"register_globals"}, 
                'allow_url_fopen' => $PHP_Vsite->{"allow_url_fopen"}, 
                'allow_url_include' => $PHP_Vsite->{"allow_url_include"}, 
                'post_max_size' => $PHP_Vsite->{"post_max_size"}, 
                'upload_max_filesize' => $PHP_Vsite->{"upload_max_filesize"},
                'max_execution_time' => $PHP_Vsite->{"max_execution_time"}, 
                'max_input_time' => $PHP_Vsite->{"max_input_time"}, 
                'max_input_vars' => $PHP_Vsite->{"max_input_vars"}, 
                'memory_limit' => $PHP_Vsite->{"memory_limit"},
                'mail.add_x_header' => 'On',
                'sendmail_path' => '/usr/sausalito/sbin/phpsendmail -t',
                'auto_prepend_file' => '/usr/sausalito/configs/php/set_php_headers.php',
                'date.timezone' => "'" . $timezone . "'",
                'mysql.default_socket' => '/var/lib/mysql/mysql.sock',
                'mysqli.default_socket' => '/var/lib/mysql/mysql.sock',
                'pdo_mysql.default_socket' => '/var/lib/mysql/mysql.sock'
        };
    }

    # Write changes to php.ini using Sauce::Util::hash_edit_function. The really GREAT thing
    # about this function is that it replaces existing values and appends those new ones that 
    # are missing in the output file. And it does it for ALL values in our hash in one go.

    $ok = Sauce::Util::editfile(
        $custom_php_ini_path,
        *Sauce::Util::hash_edit_function,
        ';',
        { 're' => '=', 'val' => ' = ' },
        $vsite_php_settings_writeoff);

    # Error handling:
    unless ($ok) {
        &debug_msg("Error while editing $custom_php_ini_path through php_vsite_handler.pl \n");
        $cce->bye('FAIL', "Error while editing $custom_php_ini_path!");
        exit(1);
    }

    # Write off vsite/php.d related extras into Vsite's php.ini - if there are any:
    if ($hard_way > 0) {
        &debug_msg("Editing $custom_php_ini_path for php.d related extras through php_vsite_handler.pl \n");
        $ok = Sauce::Util::editfile(
            $custom_php_ini_path,
            *Sauce::Util::hash_edit_function,
            ';',
            { 're' => '=', 'val' => ' = ' },
            $vsite_php_settings_writeoff_extra);

        # Error handling:
        unless ($ok) {
            &debug_msg("Error while editing $custom_php_ini_path for php.d related extras through php_vsite_handler.pl \n");
            $cce->bye('FAIL', "Error while editing $custom_php_ini_path to set php.d related extras!");
            exit(1);
        }
    }

    #
    ### Handle 'vsite_over_quota' situation:
    #
    &debug_msg("edit_php_ini(): Flag 'vsite_over_quota' is set to: " . $vsite_disk->{vsite_over_quota} . "\n");
    if ($vsite_disk->{vsite_over_quota} eq "1") {
        &debug_msg("edit_php_ini(): Setting 'disable_functions' for Situation 'vsite_over_quota' \n");
        $vsite_php_settings_over_quota->{'disable_functions'} = 'exec,system,passthru,shell_exec,popen,escapeshellcmd,proc_open,proc_nice,ini_restore,fwrite,file_put_contents,chmod,chown,mkdir,copy';
        $vsite_php_settings_over_quota->{'disable_classes'} = 'SplFileObject';

        $ok = Sauce::Util::editfile(
            $custom_php_ini_path,
            *Sauce::Util::hash_edit_function,
            ';',
            { 're' => '=', 'val' => ' = ' },
            $vsite_php_settings_over_quota);

        # Error handling:
        unless ($ok) {
            &debug_msg("Error while editing $custom_php_ini_path for 'vsite_over_quota' related extras through php_vsite_handler.pl \n");
            $cce->bye('FAIL', "Error while editing $custom_php_ini_path to set 'vsite_over_quota' related extras!");
            exit(1);
        }
    }
}

sub handle_fpm_pools {
 
    my ($php_fpm_socket) = @_;

    &debug_msg("php_fpm_socket: $php_fpm_socket\n");

    # Get new prefered owner:
    $pool_UID = $vsite_php->{'prefered_siteAdmin'};

    # Fallback to 'apache' if the user doesn't exist or is empty
    if ($pool_UID eq "" || !user_exists($pool_UID)) {
        &debug_msg("prefered_siteAdmin '$pool_UID' is empty or does not exist. Falling back to 'apache'.\n");
        $pool_UID = 'apache';
    }

    # Get sites basedir:
    $vsite_basedir = $vsite->{"basedir"};

    # Get group just to be sure:
    $pool_group = $vsite->{"name"};

    # Per-Vsite PHP directories: temp (sys_temp_dir / upload_tmp_dir)
    # and sessions (session.save_path). Both live under the Vsite's own
    # tree instead of the shared /tmp and /var/lib/php/session
    # namespaces. Parent php/ is root:root 0755; leaves belong to the
    # pool user. See ensure_vsite_php_runtime_dirs().
    $vsite_php_dir = $vsite_basedir . '/php';
    $vsite_php_tmp_dir = $vsite_php_dir . '/tmp';
    $vsite_php_sessions_dir = $vsite_php_dir . '/sessions';
    unless (ensure_vsite_php_runtime_dirs($vsite_basedir, $pool_UID, $pool_group)) {
        &debug_msg("WARNING: ensure_vsite_php_runtime_dirs failed for $vsite_basedir (handle_fpm_pools)\n");
    }

    # Pool directory:
    &debug_msg("Using " . $vsite_php->{'version'} . " pool directory: $known_php_fpm_pool_directories{$vsite_php->{'version'}} \n");
    $pool_directory = $known_php_fpm_pool_directories{$vsite_php->{'version'}};

    # Logic check for fpm_max_children: 
    if (($PHP_server->{'fpm_max_children'} < "1") || ($PHP_server->{'fpm_max_children'} > "255")) {
        $fpm_max_children = "15";
    }
    else {
        $fpm_max_children = $PHP_server->{'fpm_max_children'};
    }

    # PHP-FPM process manager and pool defaults. Vsite values override the
    # server-wide PHP values; zero/empty means to inherit the default.
    $fpm_process_manager = $PHP_Vsite->{'fpm_process_manager'};
    if ($fpm_process_manager ne 'ondemand' && $fpm_process_manager ne 'dynamic') {
        $fpm_process_manager = $PHP_server->{'fpm_process_manager'};
    }
    $fpm_process_manager = 'ondemand' if ($fpm_process_manager ne 'ondemand' && $fpm_process_manager ne 'dynamic');
    $fpm_start_servers = $PHP_Vsite->{'fpm_start_servers'} || $PHP_server->{'fpm_start_servers'};
    $fpm_start_servers = 3 if ($fpm_start_servers < 1 || $fpm_start_servers > $fpm_max_children);
    $fpm_min_spare_servers = $PHP_Vsite->{'fpm_min_spare_servers'} || $PHP_server->{'fpm_min_spare_servers'};
    $fpm_min_spare_servers = 2 if ($fpm_min_spare_servers < 1 || $fpm_min_spare_servers > $fpm_max_children);
    $fpm_max_spare_servers = $PHP_Vsite->{'fpm_max_spare_servers'} || $PHP_server->{'fpm_max_spare_servers'};
    $fpm_max_spare_servers = 5 if ($fpm_max_spare_servers < 1 || $fpm_max_spare_servers > $fpm_max_children);
    $fpm_max_spare_servers = $fpm_min_spare_servers if ($fpm_max_spare_servers < $fpm_min_spare_servers);
    $fpm_min_spare_servers = $fpm_max_spare_servers if ($fpm_min_spare_servers > $fpm_max_spare_servers);
    $fpm_process_idle_timeout = $PHP_Vsite->{'fpm_process_idle_timeout'} || $PHP_server->{'fpm_process_idle_timeout'};
    $fpm_process_idle_timeout = 30 if ($fpm_process_idle_timeout < 1 || $fpm_process_idle_timeout > 3600);
    $fpm_max_requests = defined($PHP_Vsite->{'fpm_max_requests'}) && $PHP_Vsite->{'fpm_max_requests'} ne '' ? $PHP_Vsite->{'fpm_max_requests'} : $PHP_server->{'fpm_max_requests'};
    $fpm_max_requests = 500 if ($fpm_max_requests < 0 || $fpm_max_requests > 100000);

    # Location of the PHP-FPM pool file:
    $pool_file_wildcard = '/etc/php-fpm*.d/';
    if (-d $pool_directory) {
        $pool_file = $pool_directory . "$pool_group.conf";
    }
    else {
        $pool_file = "/etc/php-fpm.d/$pool_group.conf";
    }

    if ($vsite_php->{'fpm_enabled'} == "0") {
        &debug_msg("Deleting PHP-FPM pool config for $pool_group from all pools (unlinkfile)
");
        # Delete pool file from all version dirs, rollback-safe:
        unless (remove_other_fpm_pool_files('', $pool_group)) {  # empty keep = remove all
            &debug_msg("WARNING: remove_other_fpm_pool_files failed while disabling FPM for $pool_group\n");
        }
        # Also remove the resolved $pool_file if glob missed a path:
        if (defined($pool_file) && $pool_file ne '' && (-e $pool_file || -l $pool_file)) {
            unless (Sauce::Util::unlinkfile($pool_file)) {
                &debug_msg("WARNING: unlinkfile failed for $pool_file (FPM disable)\n");
            }
        }
    }
    else {

        # Remove pool configs for THIS site from OTHER PHP version dirs
        # only. Do NOT raw-rm $pool_file before editfile: modifyfile only
        # creates a restore backup when the target still exists. A prior
        # rm left rollback with only 'R rm pool' and no old content -
        # after a failed CCE txn the site lost its pool (HTTP 503).
        &debug_msg("Removing other-version pool files for $pool_group; keeping $pool_file for editfile
");
        unless (remove_other_fpm_pool_files($pool_file, $pool_group)) {
            &debug_msg("WARNING: remove_other_fpm_pool_files failed for $pool_group (keeping $pool_file)\n");
        }

        &debug_msg("Creating PHP-FPM pool config $pool_file through php_vsite_handler.pl \n");

        #
        ### Define Pool config file contends:
        #

        $pool_conf = '; Global PHP-FPM settings for this Vsite:' . "\n";
        $pool_conf .= '[global]' . "\n";
        $pool_conf .= 'log_level = warning' . "\n";
        $pool_conf .= 'emergency_restart_threshold = 10' . "\n";
        $pool_conf .= 'emergency_restart_interval = 1m' . "\n";
        $pool_conf .= 'process_control_timeout = 10s' . "\n";
        $pool_conf .= 'daemonize = yes' . "\n";
        $pool_conf .= '' . "\n";
        $pool_conf .= '; Pool name and settings:' . "\n";
        $pool_conf .= '[' . $pool_group . ']' . "\n";
        $pool_conf .= "listen = $php_fpm_socket\n";
        $pool_conf .= 'listen.owner = apache' . "\n";
        $pool_conf .= 'listen.group = ' . $pool_group . "\n";
        $pool_conf .= 'listen.mode = 0660' . "\n";
        $pool_conf .= '' . "\n";
        $pool_conf .= '; UID/GID:' . "\n";
        $pool_conf .= 'user = ' . $pool_UID . "\n";
        $pool_conf .= 'group = ' . $pool_group . "\n";
        $pool_conf .= '' . "\n";
        $pool_conf .= '; PHP-FPM process manager and pool limits:' . "\n";
        $pool_conf .= 'pm = ' . $fpm_process_manager . "\n";
        $pool_conf .= 'pm.max_children = ' . $fpm_max_children . "\n";
        if ($fpm_process_manager eq 'dynamic') {
            $pool_conf .= 'pm.start_servers = ' . $fpm_start_servers . "\n";
            $pool_conf .= 'pm.min_spare_servers = ' . $fpm_min_spare_servers . "\n";
            $pool_conf .= 'pm.max_spare_servers = ' . $fpm_max_spare_servers . "\n";
        }
        else {
            $pool_conf .= 'pm.process_idle_timeout = ' . $fpm_process_idle_timeout . 's' . "\n";
        }
        $pool_conf .= 'pm.max_requests = ' . $fpm_max_requests . "\n";
        $pool_conf .= '' . "\n";
        $pool_conf .= '; Set session path to the per-Vsite session directory:' . "\n";
        $pool_conf .= 'php_value[session.save_handler] = files' . "\n";
        $pool_conf .= 'php_admin_value[session.save_path] = ' . $vsite_php_sessions_dir . "\n";
        $pool_conf .= '' . "\n";
        $pool_conf .= '; PHP Vsite settings' . "\n";

        # Piece the individual PHP Vsite settings together:

        if ($legacy_php == "1") {
            # These options only apply to PHP versions prior to PHP-5.3:
            if ($PHP_Vsite->{"safe_mode"} ne "") {
                $pool_conf .= 'php_admin_flag[safe_mode] = ' . $PHP_Vsite->{"safe_mode"} . "\n"; 
            }
            if ($PHP_Vsite->{"safe_mode_gid"} ne "") {
                $pool_conf .= 'php_admin_flag[safe_mode_gid] =' . $PHP_Vsite->{"safe_mode_gid"} . "\n";
            }
            if ($PHP_Vsite->{"safe_mode_allowed_env_vars"} ne "") {
                $pool_conf .= 'php_admin_value[safe_mode_allowed_env_vars] = ' . $PHP_Vsite->{"safe_mode_allowed_env_vars"} . "\n"; 
            }
            if ($PHP_Vsite->{"safe_mode_exec_dir"} ne "") {
                $pool_conf .= 'php_admin_value[safe_mode_exec_dir] = ' . $PHP_Vsite->{"safe_mode_exec_dir"} . "\n"; 
            }

            if ($PHP_Vsite->{"safe_mode_include_dir"} ne "") {
                $pool_conf .= 'php_admin_value[safe_mode_include_dir] = ' . $PHP_Vsite->{"safe_mode_include_dir"} . "\n"; 
            }
            if ($PHP_Vsite->{"safe_mode_protected_env_vars"} ne "") {
                $pool_conf .= 'php_admin_value[safe_mode_protected_env_vars] = ' . $PHP_Vsite->{"safe_mode_protected_env_vars"} . "\n"; 
            }
        }

        if ($vsite_php->{'version'} ne "PHP53") {
            &debug_msg("PHP version is $vsite_php->{'version'} - turning 'register_globals' off.\n");
            $PHP_Vsite->{"register_globals"} = "Off";
        }
        else {
            &debug_msg("Keeping 'register_globals' as it is as we're using: " . $vsite_php->{'version'} . "\n");
        }

        if ($PHP_Vsite->{"register_globals"} ne "") {
            $pool_conf .= 'php_admin_flag[register_globals] = ' . $PHP_Vsite->{"register_globals"} . "\n"; 
        }
        $pool_conf .= _fpm_admin_line('flag', 'allow_url_fopen', $PHP_Vsite->{"allow_url_fopen"});
        $pool_conf .= _fpm_admin_line('flag', 'allow_url_include', $PHP_Vsite->{"allow_url_include"});

        if ($PHP_Vsite->{"open_basedir"} ne "") {
            # Make sure the per-Vsite PHP temp and session directories are
            # reachable even if open_basedir is on. Do NOT touch the special
            # value "none" (open_basedir deliberately disabled for this Vsite):
            # appending paths would turn it into a restrictive list.
            my $obd = $PHP_Vsite->{"open_basedir"};
            if ($obd ne 'none') {
                for my $vdir ($vsite_php_tmp_dir, $vsite_php_sessions_dir) {
                    if ($obd !~ m#^$vdir/?$# and $obd !~ m#:$vdir/?$# and $obd !~ m#:$vdir/#) {
                        $obd = $obd . ':' . $vdir . '/';
                    }
                }
                $PHP_Vsite->{"open_basedir"} = $obd;
            }
            $pool_conf .= 'php_admin_value[open_basedir] = ' . $PHP_Vsite->{"open_basedir"} . "\n";
        }

        # Per-Vsite temp directories - see $vsite_php_tmp_dir above:
        $pool_conf .= 'php_admin_value[sys_temp_dir] = ' . $vsite_php_tmp_dir . "\n";
        $pool_conf .= 'php_admin_value[upload_tmp_dir] = ' . $vsite_php_tmp_dir . "\n";

        foreach my $php_limit (qw(post_max_size upload_max_filesize max_execution_time max_input_time max_input_vars memory_limit)) {
            $pool_conf .= _fpm_admin_line('value', $php_limit, $PHP_Vsite->{$php_limit});
        }
        if ($PHP_Vsite->{"memory_limit"} ne "" || (ref($fpm_php_loosen) eq 'HASH' && exists $fpm_php_loosen->{'memory_limit'})) {
            my $mem_effective = (ref($fpm_php_loosen) eq 'HASH' && exists $fpm_php_loosen->{'memory_limit'})
                ? $fpm_php_loosen->{'memory_limit'}
                : $PHP_Vsite->{"memory_limit"};
            &debug_msg("Setting 'memory_limit' to $mem_effective \n");
        }

        # Email related:
        $pool_conf .= 'php_admin_flag[mail.add_x_header] = On' . "\n";
        $pool_conf .= 'php_admin_value[sendmail_path] = /usr/sausalito/sbin/phpsendmail -t' . "\n";
        $pool_conf .= 'php_admin_value[auto_prepend_file] = /usr/sausalito/configs/php/set_php_headers.php' . "\n";

        #
        ### Handle 'vsite_over_quota' situation:
        #
        if ($vsite_disk->{vsite_over_quota} eq "1") {
            $pool_conf .= 'php_value[disable_functions] = "exec,system,passthru,shell_exec,popen,escapeshellcmd,proc_open,proc_nice,ini_restore,fwrite,file_put_contents,chmod,chown,mkdir,copy"' . "\n";
            $pool_conf .= 'php_value[disable_classes] = "SplFileObject"' . "\n";
        }

        # Add vsite/php.d/* include related extras:
        $pool_conf .= "; From $custom_php_include_dir/:\n";
        if (ref($fpm_php_loosen) eq 'HASH' && scalar(keys %{$fpm_php_loosen})) {
            my @loosen_notes = ();
            foreach my $php_key (sort keys %{$fpm_php_loosen}) {
                push @loosen_notes, $php_key . '=' . $fpm_php_loosen->{$php_key};
            }
            $pool_conf .= '; php.d loosened (CODB baseline unchanged): ' . join(', ', @loosen_notes) . "\n";
        }
        $pool_conf .= $php_fpm_extra_cfg;

        # Edit the Pool config file or die!:
        &debug_msg("Editing PHP-FPM pool config $pool_file through php_vsite_handler.pl \n");

        if(!Sauce::Util::editfile($pool_file, *pool_printer)) {
            &debug_msg("Failed to edit PHP-FPM pool config $pool_file through php_vsite_handler.pl \n");
            $cce->bye('FAIL', '[[base-apache.cantEditVhost]]');
            exit(1);
        }

        system("/usr/bin/chmod 644 $pool_file");

        # Make sure the used PHP-FPM is enabled:
        $VsitePhpVer = $vsite_php->{'version'};

        &debug_msg("Tell Sauce::Service to enable $known_php_services{$VsitePhpVer}\n");
        service_set_init($known_php_services{$VsitePhpVer}, 'on');
    }

    if (($vsite_php->{'fpm_enabled'} eq "0") && ($php_fpm_socket ne '')) {
        &debug_msg("Removing $php_fpm_socket\n");
        if (-e $php_fpm_socket) {
            &debug_msg("Removing $php_fpm_socket\n");
            system("rm $php_fpm_socket");
        }
        else {
            &debug_msg("File $php_fpm_socket does not exist, skipping removal.\n");
        }
    }
}

sub nginx_printer {
    ($in, $out) = @_;
    print $out $nginx_vhost_conf;
    return 1;
}


# ---------------------------------------------------------------------------
# Per-Vsite PHP runtime tree under <basedir>/php
# Parent php/ is root:root 0755 so a siteAdmin cannot replace tmp/sessions
# with a symlink that root would later chown/chmod (LPE). Leaves:
#   php/tmp      -> siteAdmin:siteX 1777 (sticky, like /tmp)
#   php/sessions -> siteAdmin:siteX 0700
# Any symlink or non-directory at those paths is moved aside first; we never
# follow a user-controlled link with chown/chmod as root.
# ---------------------------------------------------------------------------
sub ensure_vsite_php_runtime_dirs {
    my ($basedir, $leaf_uid_name, $leaf_gid_name) = @_;
    return 0 unless (defined($basedir) && $basedir ne '' && -d $basedir);

    my $php_dir = $basedir . '/php';
    my $tmp_dir = $php_dir . '/tmp';
    my $sess_dir = $php_dir . '/sessions';

    my $leaf_uid = $leaf_uid_name;
    if (!defined($leaf_uid) || $leaf_uid eq '' || !user_exists($leaf_uid)) {
        $leaf_uid = 'apache';
    }
    my $leaf_gid = $leaf_gid_name;
    $leaf_gid = 'apache' if (!defined($leaf_gid) || $leaf_gid eq '');

    # 1) Parent first (root-owned) - closes the rename/symlink race.
    #    If this fails, do NOT touch leaves (siteAdmin-owned parent + leaf
    #    chown/chmod is the LPE surface we are closing).
    unless (_ensure_real_dir($php_dir, 'root', 'root', 0755)) {
        &debug_msg("ensure_vsite_php_runtime_dirs: FAILED to harden parent $php_dir - aborting leaf steps\n");
        return 0;
    }

    # 2) Leaves owned by the pool/siteAdmin user.
    unless (_ensure_real_dir($tmp_dir, $leaf_uid, $leaf_gid, 01777)) {
        &debug_msg("ensure_vsite_php_runtime_dirs: FAILED on $tmp_dir\n");
        return 0;
    }
    unless (_ensure_real_dir($sess_dir, $leaf_uid, $leaf_gid, 0700)) {
        &debug_msg("ensure_vsite_php_runtime_dirs: FAILED on $sess_dir\n");
        return 0;
    }

    return 1;
}

sub _ensure_real_dir {
    my ($path, $owner, $group, $mode) = @_;
    return 0 unless (defined($path) && $path ne '');

    my @lst = lstat($path);
    if (@lst) {
        if (-l _) {
            my $aside = $path . '.symlink-removed.' . time() . '.' . $$;
            if (rename($path, $aside)) {
                &debug_msg("Moved symlink $path aside to $aside\n");
            } else {
                &debug_msg("FAILED to move symlink $path aside: $!\n");
                return 0;
            }
        }
        elsif (! -d _) {
            my $aside = $path . '.not-a-dir.' . time() . '.' . $$;
            if (rename($path, $aside)) {
                &debug_msg("Moved non-directory $path aside to $aside\n");
            } else {
                &debug_msg("FAILED to move non-directory $path aside: $!\n");
                return 0;
            }
        }
    }

    if (! -e $path) {
        # mkdir -p for parent and leaves; check exit status.
        if (system('/bin/mkdir', '-p', '--', $path) != 0) {
            &debug_msg("FAILED mkdir -p $path (exit $?)\n");
            return 0;
        }
    }

    # Refuse to touch if still a symlink (TOCTOU / failed rename).
    @lst = lstat($path);
    if (!@lst || -l _ || ! -d _) {
        &debug_msg("Refusing chown/chmod on $path - not a real directory\n");
        return 0;
    }

    # Path-based chown/chmod are safe only while the parent is root-owned
    # and this path is a real directory (checked above).
    if (system('/bin/chown', '--', $owner . ':' . $group, $path) != 0) {
        &debug_msg("FAILED chown $owner:$group $path (exit $?)\n");
        return 0;
    }
    if (system('/bin/chmod', sprintf('%04o', $mode), $path) != 0) {
        &debug_msg("FAILED chmod " . sprintf('%04o', $mode) . " $path (exit $?)\n");
        return 0;
    }
    return 1;
}

sub remove_other_fpm_pool_files {
    # Remove $pool_group.conf from every php-fpm pool dir EXCEPT $keep_file,
    # using Sauce::Util::unlinkfile so a CCE rollback can restore them.
    # Returns 1 if all unlinks succeeded (or nothing to do), 0 on any failure.
    my ($keep_file, $pool_group) = @_;
    return 1 unless (defined($pool_group) && $pool_group ne '');
    my $ok = 1;
    my @candidates = glob('/etc/php-fpm.d/' . $pool_group . '.conf');
    push @candidates, glob('/etc/php-fpm-[0-9]*.d/' . $pool_group . '.conf');
    for my $pf (@candidates) {
        next unless (defined($pf) && $pf ne '');
        next if (defined($keep_file) && $keep_file ne '' && $pf eq $keep_file);
        next unless (-e $pf || -l $pf);
        &debug_msg("Removing other-version FPM pool file $pf (unlinkfile)\n");
        unless (Sauce::Util::unlinkfile($pf)) {
            &debug_msg("FAILED unlinkfile $pf\n");
            $ok = 0;
        }
    }
    return $ok;
}

sub user_exists {
    my $user = shift;
    return (getpwnam($user)) ? 1 : 0;
}

# 
# Copyright (c) 2008-2026 Michael Stauber, SOLARSPEED.NET
# Copyright (c) 2008-2026 Team BlueOnyx, BLUEONYX.IT
# Copyright (c) 2003 Sun Microsystems, Inc. 
# All Rights Reserved.
# 
# 1. Redistributions of source code must retain the above copyright 
#     notice, this list of conditions and the following disclaimer.
# 
# 2. Redistributions in binary form must reproduce the above copyright 
#     notice, this list of conditions and the following disclaimer in 
#     the documentation and/or other materials provided with the 
#     distribution.
# 
# 3. Neither the name of the copyright holder nor the names of its 
#     contributors may be used to endorse or promote products derived 
#     from this software without specific prior written permission.
# 
# THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS 
# "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT 
# LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS 
# FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE 
# COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, 
# INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, 
# BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; 
# LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER 
# CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT 
# LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN 
# ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE 
# POSSIBILITY OF SUCH DAMAGE.
# 
# You acknowledge that this software is not designed or intended for 
# use in the design, construction, operation or maintenance of any 
# nuclear facility.
# 
