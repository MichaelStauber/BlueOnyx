#
# Spec file for blueonyx-kemtrail
# Ships Nextron Labs KEMtrail (Apache-2.0) as a prebuilt x86_64 musl binary.
# Upstream: https://github.com/Nextron-Labs/KEMtrail
#

Name:           blueonyx-kemtrail
Version:        0.3.0
Release:        1%{?dist}
Summary:        PQC readiness scanner for TLS and SSH (KEMtrail)
Packager:       Michael Stauber <mstauber@blueonyx.it>
Vendor:         Nextron Labs / Project BlueOnyx
URL:            https://github.com/Nextron-Labs/KEMtrail
License:        Apache-2.0
Group:          System Environment/BlueOnyx
BuildRoot:      %{_tmppath}/%{name}-%{version}-root
ExclusiveArch:  x86_64
Distribution:   BlueOnyx
Source0:        %{name}-%{version}.tar.gz

%description
KEMtrail assesses TLS and SSH endpoints for post-quantum cryptography
migration. For each service it reports supported key-exchange options
(classical, hybrid, PQ), what a modern client negotiates, and whether
classical-only clients can still connect.

This BlueOnyx package installs the upstream release binary (static musl
build) as /usr/bin/kemtrail. CLI ops tool only - not Active Monitor.

%prep
%setup -q -n %{name}-%{version}

%build
# Binary distribution - nothing to compile.

%install
rm -rf %{buildroot}
mkdir -p %{buildroot}%{_bindir}
mkdir -p %{buildroot}%{_docdir}/%{name}
install -m 755 kemtrail %{buildroot}%{_bindir}/kemtrail
if [ -f README.md ]; then
  cp -a README.md %{buildroot}%{_docdir}/%{name}/
fi
for L in LICENSE LICENSE.txt LICENSE-APACHE NOTICE; do
  if [ -f "$L" ]; then
    cp -a "$L" %{buildroot}%{_docdir}/%{name}/
  fi
done
# Always ship a short BX note
cat > %{buildroot}%{_docdir}/%{name}/BLUEONYX.txt << 'EOF'
BlueOnyx package of upstream KEMtrail (https://github.com/Nextron-Labs/KEMtrail).
Prebuilt x86_64-unknown-linux-musl release binary. Not integrated into Active Monitor.
EOF

%files
%defattr(-,root,root,-)
%{_bindir}/kemtrail
%doc %{_docdir}/%{name}

%changelog
* Fri Dec 04 2026 Michael Stauber <mstauber@blueonyx.it> - 0.3.0-1
- Initial BlueOnyx package of KEMtrail v0.3.0 (x86_64 musl release binary).
- CLI inventory aid for TLS/SSH PQC readiness; no AM integration.
