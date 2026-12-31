#!/usr/bin/perl -w -I/usr/sausalito/perl
#
# $Id: tmpTime.pl
#

use CCE;
use Sauce::Util;

my $cce = new CCE(Namespace => "TempTime");
$cce->connectfd();

my $time_obj = $cce->event_object();

# set the ntp Address and toggle the ntp server based upon its existence
my $ntpAddress = $time_obj->{ntpAddress};
my $epochTime = $time_obj->{epochTime};
my $timeZone = $time_obj->{timeZone};

if (defined($ntpAddress) && ($ntpAddress ne '') && !ntp_address_ok($ntpAddress)) {
    $cce->baddata(0, 'ntpAddress', '[[base-time.ntpAddress_invalid]]');
    $cce->bye('FAIL');
    exit(1);
}

if (($timeZone) && ($epochTime)) {
    # Set Time, Timezone and NTP Server Address.
    # List-form exec: do not pass the values through a shell.
    # Fork so this handler can release CCE before setTime writes System.Time.
    my $ntpArg = defined($ntpAddress) ? $ntpAddress : '';
    local $SIG{CHLD} = 'IGNORE';
    my $pid = fork();
    if (defined($pid) && ($pid == 0)) {
        exec('/usr/sausalito/sbin/setTime', $epochTime, $timeZone, $ntpArg, 'true');
        exit 1;
    }
}

$cce->bye('SUCCESS');
exit 0;

sub ntp_address_ok {
    my $addr = shift;
    return 0 if !defined($addr) || $addr eq '';
    require Socket;
    if ($addr =~ /:/) {
        return defined(Socket::inet_pton(Socket::AF_INET6(), $addr)) ? 1 : 0;
    }
    if ($addr =~ /\A[0-9.]+\z/) {
        return defined(Socket::inet_pton(Socket::AF_INET(), $addr)) ? 1 : 0;
    }
    return 0 if length($addr) > 253;
    return ($addr =~ /\A[0-9A-Za-z](?:[0-9A-Za-z\-]{0,61}[0-9A-Za-z])?(?:\.[0-9A-Za-z](?:[0-9A-Za-z\-]{0,61}[0-9A-Za-z])?)*\z/) ? 1 : 0;
}

# 
# Copyright (c) 2008-2022 Michael Stauber, SOLARSPEED.NET
# Copyright (c) 2008-2022 Team BlueOnyx, BLUEONYX.IT
# All Rights Reserved.
# 
# 1. Redistributions of source code must retain the above copyright 
#    notice, this list of conditions and the following disclaimer.
# 
# 2. Redistributions in binary form must reproduce the above copyright 
#    notice, this list of conditions and the following disclaimer in 
#    the documentation and/or other materials provided with the 
#    distribution.
# 
# 3. Neither the name of the copyright holder nor the names of its 
#    contributors may be used to endorse or promote products derived 
#    from this software without specific prior written permission.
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