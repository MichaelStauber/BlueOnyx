<?php

/**
 * ServerScriptHelper.php
 *
 * BlueOnyx ServerScriptHelper for Codeigniter
 *
 * Description:
 *
 * This class is designed to ease the development of server-side scripts. It is
 * a library of commonly used functions.
 *
 * applicability:
 * Server-side scripts that uses session, UIFC, I18n and/or CCE.
 *
 * Usage:
 *
 * Construct a new ServerScriptHelper at the start of every server-side script.
 * It will automagically get session information, knows who is the login user
 * and connect to CCE to find out more information about the user. The "get"
 * methods can be used to get information about the script. Always call
 * destructor() at the end of the scripts. Don't forget.
 *
 * @package   ServerScriptHelper
 * @author    Michael Stauber, Patrick Bose, Kevin K.M. Chiu
 * @link      http://www.blueonyx.it
 * @license   http://devel.blueonyx.it/pub/BlueOnyx/licenses/SUN-modified-BSD-License.txt
 * @version   2.0
 */

include_once("System.php");
include_once("I18n.php");
include_once("ArrayPacker.php");

// CapCache is legacy global-namespace code like this file, so the CI4
// autoloader will never find it. It lives next to this file; anchor the
// include to __DIR__ so it resolves regardless of include_path or CWD.
include_once(__DIR__ . '/CapCache.php');

// The cache helper is an optimisation, not a prerequisite. If it is missing
// (incomplete package, botched deploy) log it and fall back to no caching
// instead of taking the whole GUI down with a fatal error.
if (!class_exists('CapCache', FALSE)) {
    $capcache_msg = 'ServerScriptHelper.php: CapCache.php not found next to ' . __FILE__ . ' - capability cache disabled';
    if (function_exists('bx_error_log')) {
        bx_error_log($capcache_msg);
    }
    else {
        error_log($capcache_msg);
    }
}

class ServerScriptHelper {

    //
    // private variables
    //

    var $cceClient;
    // hash of "<domain>/<localePreference>" to i18n objects
    var $i18n;
    var $loginName;
    var $sessionId;
    // TRUE only after the constructor's authkey() succeeded for this
    // loginName/sessionId pair. shell()/popen()/fork() must not run
    // otherwise. Not touched by the no-auth pages - they never call them.
    var $authOK = FALSE;
    var $loginUser;
    var $isMonterey;

    var $capabilities;
    var $errors;
    var $BxPageTemp;
    var $debugActive;
    var $DEBUG;
    var $capabilityGroups;
    var $notCapabilityGroups;
    var $_gotAllCapabilityGroups;
    // TRUE only when every CapabilityGroup that CCE reported was really read.
    // A partial read (CCEd restarting mid-fetch) must never count as complete.
    public $groups_complete = FALSE;
    var $_listAllowed;
    var $_debug;

    var $CAPABILITIESGLOBALOBJECT;

    var $gui_theme;

    //
    // public functions
    //

    // description: constructor
    // param: sessionId: the session Id in string. Optional.
    //     If not supplied, cookie setting is used.
    // param: loginName: the login name of the user in string. Optional.
    //     If not supplied, , cookie setting is used.
    //function ServerScriptHelper($sessionId = "", $loginName = "") {
    function __construct($sessionId = "", $loginName = "") {

        $this->gui_theme = 'elmer';
        include_once("uifc2/HtmlComponentFactory.php");
        include_once("uifc2/Stylist.php");

        // Set default allowed list for capabilities:
        $this->_listAllowed = array();
        $seen = array();

        $CI =& get_instance();
        $BX_SESSION = $CI->getBX_SESSION();

        // Get $sessionId and $loginName from Cookie (if they are set):
        if (!isset($sessionId)) {
            $sessionId = $BX_SESSION['sessionId'];
        }
        if (!isset($loginName)) {    
            $loginName = $BX_SESSION['loginName'];
        }

        if (is_file("/etc/DEBUG")) {
            $this->setDebug(TRUE);
        }
        else {
            $this->setDebug(FALSE);
        }

        // save parameters
        $this->loginName = $loginName;
        $this->sessionId = $sessionId;

        // Check if debugging is active
        if (is_file("/etc/DEBUGSSH")) {
            $this->debugActive = TRUE;
        }
        else {
            $this->debugActive = FALSE;
        }

        // initialize cceClient
        // does authentication via CCE
        $system = new System();

        $product = $this->getProductCode();

        $this->isMonterey = preg_match("/35[0-9][0-9]R/", $product);

        // Capability Stuff:
        $this->capabilityGroups = array();
        $this->capabilities = array();
        $this->notCapabilityGroups = array();
        $this->_listAllowed = array();


        // If we get here, CCEd should be running.
        if ($this->hasCCE()) {

            // Re-Use cceClient from BaseController if already up:
            if ($CI->getCCE()) {
                $this->cceClient = $CI->getCCE();
            }

            // No cceClient yet? Fire one up!
            if (!isset($this->cceClient)) {
                $this->cceClient = new CceClient();
            }

            // only AUTH if not on Monterey
            if (!$this->isMonterey) {

                // Handle redirects to login URL with /expired/true/target/<target> set:
                $uri = $CI->bx_get_gui_url();
                self::debug_log("ServerScriptHelper: Request-URI: " . $uri['actual']);
                //self::debug_log("ServerScriptHelper: Request-URI expired: " . $uri['expired']);

                if (($this->loginName == '') || ($this->sessionId == '')) {
                    self::debug_log("ServerScriptHelper.ServerScriptHelper(): Not running authkey() due to missing loginName/sessionId!");
                    // Missing credentials must NOT hard-redirect from this
                    // constructor. Historically this branch used
                    // return redirect()->to(.../login), which is a no-op inside
                    // a constructor - so unauthenticated pages (e.g. /base/cron
                    // for NewLinQ license refresh) kept running, and protected
                    // UI enforced auth in BxPage via /expired/true/target/... .
                    // Turning that into header()+exit broke every no-auth page
                    // and short-circuited BxPage. Skip authkey and continue.
                    $data['expired_url'] = $uri['expired'];
                    session()->set($data);
                }

                if (($this->loginName != '') && ($this->sessionId != '')) {

                    // Only authkey() if we have credentials:
                    $auth_attempt = $this->cceClient->authkey($this->loginName, $this->sessionId);

                    if ($auth_attempt) {
                        $this->authOK = TRUE;
                    }

                    if (!$auth_attempt) {
                        $CI =& get_instance();
                        // Auth failed. We redirect to GUI login page. But to speed things up we delete the cookies to prevent that another authkey is tried with them:
                        if (isset($_COOKIE['loginName'])) {
                            $CI->setBX_SESSION_loginName('');
                        }
                        if (isset($_COOKIE['sessionId'])) {
                            $CI->setBX_SESSION_sessionId('');
                        }
                        self::debug_log("ServerScriptHelper.ServerScriptHelper(): Cannot authenticate to CCE (login name: $loginName, session ID: $sessionId)");
                        // Failed authkey() must stop here: continuing would leave
                        // sessionId='' and no loginUser (empty $access). Send the
                        // operator to /expired/true/target/<path> so login can
                        // return them to the page they asked for.
                        header('Location: ' . base_url() . ltrim($uri['expired'], '/'));
                        exit;
                    }

                    // Auth succeeded. Get logged in Users details:
                    if (isset($_SESSION['loginUser']['name']) && ($_SESSION['loginUser']['name'] == $this->loginName)) {
                        self::debug_log("ServerScriptHelper: Setting 'loginUser' from Sesion-Data");
                        $this->loginUser = $_SESSION['loginUser'];
                    }
                    else {
                        // No session data, or data for a *different* user (browser
                        // reused after a login switch). Falling through with an
                        // unset loginUser is not an option: everything downstream
                        // would then see a user without any rights - silently.
                        self::debug_log("ServerScriptHelper: No usable Session-Data for 'loginUser'. Doing WHOAMI");
                        $who = $this->cceClient->whoami();
                        $this->loginUser = ($who != '') ? $this->cceClient->get($who) : FALSE;
                        if ((!is_array($this->loginUser)) || (count($this->loginUser) == 0)) {
                            // whoami() can come back empty on a fresh handle - ask by
                            // name instead of giving up.
                            self::debug_log("ServerScriptHelper: WHOAMI unusable. Fetching User object by name");
                            $this->loginUser = $this->cceClient->getObject("User", array("name" => $this->loginName));
                        }
                        if ((!is_array($this->loginUser)) || (count($this->loginUser) == 0)) {
                            bx_error_log("ServerScriptHelper: no loginUser for '" . $this->loginName . "' - every capability check will deny");
                            $this->loginUser = array();
                        }
                    }

                    // Initialize
                    $this->i18n = array();
                    // initialize timezone
                    $systemTimeZone = @date_default_timezone_get();
                    self::debug_log("ServerScriptHelper.systemTimeZone: $systemTimeZone");
                    if (!$systemTimeZone) {
                        if (isset($_SESSION['System'])) {
                            if (is_array($_SESSION['System'])) {
                                self::debug_log("ServerScriptHelper.systemTimeZone: Returning Session saved System object");
                                $timeObj = $this->cceClient->get($_SESSION['System']['OID'], "Time");
                            }
                            else {
                                self::debug_log("ServerScriptHelper.systemTimeZone: Fetching System object directly");
                                $timeObj = $this->cceClient->getObject("System", array(), "Time");
                            }
                        }
                        else {
                            self::debug_log("ServerScriptHelper.systemTimeZone: Fetching System object directly");
                            $timeObj = $this->cceClient->getObject("System", array(), "Time");
                        }
                        if ((!isset($timeObj["timeZone"])) || ($timeObj["timeZone"] == '')) {
                            $timeObj["timeZone"] = "America/New_York";
                            $systemTimeZone = $timeObj["timeZone"];
                        }
                        else {
                            $systemTimeZone = $timeObj["timeZone"];
                        }
                        self::debug_log("ServerScriptHelper.systemTimeZone: $systemTimeZone");
                    }

                    @date_default_timezone_set($systemTimeZone);

                    // UserShell:
                    if (!isset($_SESSION['userShell'])) {
                        self::debug_log("ServerScriptHelper.usershell: Fetching Shell Namespace for User from CODB");
                        $userShell = $this->cceClient->get($this->loginUser['OID'], 'Shell');
                    }
                    else {
                        self::debug_log("ServerScriptHelper.usershell: Fetching Shell Namespace for User from Sesion-Data");
                        $userShell['enabled'] = $_SESSION['userShell'];
                    }

                    // Store BX_SESSION and initialize Session-Data:
                    $CI->setBX_SESSION($loginName, $sessionId, $this->loginUser, $userShell['enabled']);
                    $CI->setUserLogged($sessionId);
                }
            }
        }
    }

    public function getBxPage() {
        return $this->BxPageTemp;
    }

    public function setBxPage($page) {
        $this->BxPageTemp = $page;
    }

    // description: destructor
    function destructor($whodidit='') {
        if ($this->hasCCE()) {
            if ($whodidit != '') {
                if ($this->DEBUG) {
                    self::debug_log("ServerScriptHelper: BYE initiated by: $whodidit");
                }
            }
            $this->cceClient->bye();
        }

        // clean up cache
        unset($this->i18n);
    }

    // description: Returns the contents of a file using the unix permissions 
    //   granted to the current CCE user
    // param: filename: The filename of the file to be opened
    // returns: the contents of the file
    function getFile($filename) {
        $rv = $this->shell("/bin/ls -s --block-size=1 " . escapeshellarg($filename), $ls);
        if (!$rv) {
            preg_match("/^([0-9]+)[[:space:]]/", $ls, $regs);
            $size = $regs[1];
            $fh = $this->popen("/bin/cat " . escapeshellarg($filename));
            // Removed by: Brian Smith
            // Reason    : would not load past 4096 bytes
            // $ret = fread($fh, $size);  

            // Fix.  Loop through until it is finished
            $ret = "";
            while ( !feof($fh) ) {
                $ret .= fgets($fh);
            }
        }
        if (isset($fh)) {
            pclose($fh);
        }
        return $ret;
    }

    // description: Writes the given data into the given file as the currently
    //   logged in user.  The current user becomes the owner, 'users' is the group
    //   and the permissions are 0600.
    // param: filename: Name of the file to write
    // param: data: data to be written to the file
    // TODO: This needs error checking
    function putFile($filename, $data) {
        $fh = $this->popen("/usr/sausalito/sbin/writeFile.pl " . escapeshellarg($filename), "w");
        fwrite($fh, $data);
        pclose($fh);
    }

    // description: given a capabilitygroup name, this function will expand it
    //   and it's children into a list composed of both capabilitygroup names and
    //   and cce-level capabilities
    // param: capName - the name of the capability to be expanded.
    // returns: an expanded list of the capabilities entailed by $capName 
    function expandCaps($capName, $seen = array()) {
        if ($this->capabilities == null) {
            $this->capabilities = $this->getGlobalCapabilitiesObject($this->cceClient);
        }

        // Return value used to be this, but this doesn't work:
        //return $this->capabilities->expandCaps($capName, $seen);
        $returnCap = array();
        foreach ($this->getAllCapabilityGroups() as $capA => $capContend) {
            if ($capContend['CLASS'] == "CapabilityGroup") {
                if ($capContend['name'] == $capName) {
                    if (!in_array($capName, $returnCap)) {
                        $returnCap[] = $capName;
                    }
                    $tmpreturnCap = scalar_to_array($capContend['capabilities']);
                    foreach ($tmpreturnCap as $key => $value) {
                        if (!in_array($value, $returnCap)) {
                            $returnCap[] = $value;
                        }
                    }
                }
                else {
                    if (!in_array($capName, $returnCap)) {
                        $returnCap[] = $capName;
                    }
                }
            }
        }
        return $returnCap;
    }

    // description: returns the global capabilities object
    function getCapabilitiesObject() {
        if ($this->capabilities == null) {
            $this->capabilities = $this->getGlobalCapabilitiesObject($this->cceClient);
            return $this->capabilities;
        }
    }
      

    // description: opens a read-only stream wrapped by CCE
    // param: program: A string containing the program to execute, including
    //   the path and any arguments
    // param: mode: The mode to use in this popen
    // param: runas: the user to run the program as, defaults to the currently
    //  logged in user if not specified
    // returns: a file handle to be read from
    function popen($cmd, $mode = "r", $runas = "") {
        // Refuse before ccewrap is started: only the constructor-verified
        // session id is used. Previously this read BX_SESSION again on every
        // call, which could differ from what the constructor authenticated.
        if (($this->authOK !== TRUE) || ($this->loginName == '') || ($this->sessionId == '') || ($this->sessionId === '000000000000000000000000000000000000000000000000000000000000000')) {
            $this->_shell_audit("popen", $cmd, $runas, -1, "none");
            return FALSE;
        }
        $sessionId = $this->sessionId;
        $product = $this->getProductCode();
        $this->isMonterey = preg_match("/35[0-9][0-9]R/", $product);

        putenv("CCE_SESSIONID=" . $sessionId);
        putenv("CCE_USERNAME=" . $this->loginName);
        putenv("CCE_REQUESTUSER=" . $runas);
        putenv('PERL_BADLANG=0');

        // NOTE: escapeshellcmd() is deliberately NOT applied to $cmd here.
        // See shell() for the rationale.

        if ($this->isMonterey) {
            $handle = popen("$cmd", $mode);
            $this->_shell_audit("popen", $cmd, $runas, ($handle ? 0 : -2), "self");
        }
        else {
            $handle = popen("/usr/sausalito/bin/ccewrap $cmd", $mode);
            $this->_shell_audit("popen", $cmd, $runas, ($handle ? 0 : -2), "self");
        }
        putenv("CCE_SESSIONID=");
        putenv("CCE_USERNAME=");
        putenv('CCE_REQUESTUSER=');

        return $handle;
    }

    // description: write one audit line for every shell()/popen()/fork() attempt
    // param: kind: "shell", "popen" or "fork"
    // param: cmd: the command line as it would be handed to ccewrap
    // param: runas: the requested user (may be empty)
    // param: ret: ccewrap exit code (0 = success, -1 = refused before start)
    // param: sessionUsed: "self" (the constructor-verified one), "none"
    // Only the program name is logged for successful runs without shell
    // metacharacters - many callers pass passwords or file contents. The full
    // command line goes to the log only when metacharacters are present
    // (possible injection) or the start was refused.
    // The session id is logged trimmed and hashed, never in clear text.
    function _shell_audit($kind, $cmd, $runas, $ret, $sessionUsed) {
        // fork() appends this background plumbing to $cmd before calling
        // shell(). It is our own redirection, not attacker input, so it is
        // removed before the metacharacter test. Everything else in $cmd
        // still counts.
        $plumbing = ' >/dev/null 2>&1 < /dev/null &';
        $test = (substr($cmd, -strlen($plumbing)) === $plumbing)
            ? substr($cmd, 0, -strlen($plumbing)) : $cmd;
        $prog = strtok($test, " ");
        $hasMeta = (bool)preg_match('/[|;&`<>$~\n]/', $test);
        $sid = '';
        if (($this->sessionId != '') && ($this->sessionId !== '000000000000000000000000000000000000000000000000000000000000000')) {
            $sid = substr(sha1($this->sessionId), 0, 8);
        }
        $msg = "ServerScriptHelper::" . $kind . " "
            . ($ret === 0 ? "OK" : "FAILED")
            . " user=" . $this->loginName
            . " session=" . ($sid === '' ? "(none)" : $sid)
            . " sessionUsed=" . $sessionUsed
            . " runas=" . $runas
            . " ret=" . $ret
            . " prog=" . $prog;
        if ($ret === 51) {
            $msg .= " (exit 51: validateCommand or setuid, see ccewrap log)";
        }
        if (($ret !== 0) || $hasMeta) {
            $msg .= " cmd=" . $this->_shell_audit_mask($cmd);
        }
        if (function_exists('bx_error_log')) {
            bx_error_log($msg);
        }
        else {
            error_log($msg);
        }
    }

    // description: mask secrets in a command line before it is logged
    // param: cmd: the command line as it would be handed to ccewrap
    // return: command line with secret values replaced by <redacted>
    // Callers hand passwords, API tokens and TOTP provisioning URLs to shell()
    // (passwd, htpasswd, qrencode -o ... otpauth://totp/...?secret=...).
    // The full line is only logged on failure or metacharacters, and then it
    // must not carry those values into a world-readable log file.
    function _shell_audit_mask($cmd) {
        $masked = $cmd;
        // otpauth://totp/...?secret=XXXX&issuer=... -> secret=<redacted>
        $masked = preg_replace('/(otpauth:\/\/[^\s\'"]*?[?&]secret=)[^\s\'"]*/', '$1<redacted>', $masked);
        // any other secret=/password=/passwd=/token=/api_key= value
        $masked = preg_replace('/((?:secret|password|passwd|pass|token|api_key|apikey|auth_key|encryption_key)=)[^\s\'"]*/i', '$1<redacted>', $masked);
        // single-quoted arguments that look like a credential: long base64 or
        // hex blobs, and the password argument of htpasswd/passwd style calls
        // that follow a username.
        $masked = preg_replace_callback(
            "/'(?:[A-Za-z0-9+\/=]{20,}|[0-9a-fA-F]{16,})'/",
            function ($m) {
                return "'<redacted>'";
            },
            $masked
        );
        // last argument of password-setting tools, but never a plain path
        if (preg_match('/(?:^|\/)(?:htpasswd|passwd|chpasswd)\b/', $masked)
            && preg_match('/\s+(?!\/)(\S+)$/', $masked)) {
            $masked = preg_replace('/\s+(?!\/)(\S+)$/', ' <redacted>', $masked);
        }
        return $masked;
    }

    // description: allows one to execute a program as
    //   the currently logged in user
    // param: program: A string containing program to execute, including 
    //   path and any arguments
    // param: output variable that picks up the output sent by the program
    // param: the user to run this program as (defaults to the currently
    //   logged in user 
    // returns: 0 an success, errno on error
    function shell($cmd, &$output, $runas="", $sessionId="") {
        $CI =& get_instance();
        // Refuse before ccewrap is started: the constructor must have
        // authenticated this loginName/sessionId pair, and a session id must
        // be present. A caller-supplied different id is discarded - only the
        // constructor-verified $this->sessionId is handed to ccewrap.
        if (($this->authOK !== TRUE) || ($this->loginName == '') || ($this->sessionId == '') || ($this->sessionId === '000000000000000000000000000000000000000000000000000000000000000')) {
            $this->_shell_audit("shell", $cmd, $runas, -1, "none");
            return -1;
        }
        $sessionId = $this->sessionId;
        $product = $this->getProductCode();
        $this->isMonterey = preg_match("/35[0-9][0-9]R/", $product);

        // call ccewrap
        // NOTE: escapeshellcmd() is NOT applied here because the codebase
        // relies on shell metacharacters (pipes |, tilde ~ expansion,
        // redirects >, $var expansion, awk $1, etc.) in many callers.
        // For safe argument handling, use shell_array() instead.
        putenv("CCE_SESSIONID=". $sessionId);
        putenv("CCE_USERNAME=". $this->loginName);
        putenv("CCE_REQUESTUSER=". $runas);
        putenv("PERL_BADLANG=0");

        if ($this->isMonterey) {
            exec("$cmd", $array, $ret);
            $this->_shell_audit("shell", $cmd, $runas, $ret, "self");
        }
        else {
            exec("/usr/sausalito/bin/ccewrap $cmd", $array, $ret);
            $this->_shell_audit("shell", $cmd, $runas, $ret, "self");
        }

        // prepare return
        //while (list($key,$val)=each($array)) {
        //    $output .= "$val\n";  
        //}
        foreach ($array as $key => $value) {
            $output .= $value . "\n";
        }
        //$output = $array;

        // clean up
        putenv("CCE_SESSIONID=");
        putenv("CCE_USERNAME=");
        putenv("CCE_REQUESTUSER=");

        return $ret;
    }

    // description: safe alternative to shell() that escapes each argument
    // param: argv: array of strings, [program, arg1, arg2, ...]
    // param: output: reference for stdout
    // param: runas: the user to run this program as (defaults to current)
    // param: sessionId: optional
    // returns: 0 on success, errno on error
    function shell_array($argv, &$output, $runas="", $sessionId="") {
        if (!is_array($argv) || count($argv) == 0) {
            return -1;
        }
        // Build a safe command string with escapeshellarg() on every element
        $parts = array();
        foreach ($argv as $arg) {
            $parts[] = escapeshellarg((string)$arg);
        }
        $cmd = implode(' ', $parts);
        // Delegate to shell() — already handled by the existing environment setup
        return $this->shell($cmd, $output, $runas, $sessionId);
    }

    // description: allows one to fork a program as
    //   the currently logged in user.  Notice that NO interaction between the 
    //   called program and the caller can be made.
    // param: program: A string containing program to execute, including 
    //   path and any arguments
    // param: the user this program should run as.  Defaults to the currently
    //   logged in user
    // returns: 0 an success, errno on error
    function fork($cmd, $runas = "") {
        // shell() applies the authOK/session gate and writes its own audit
        // line. The extra fork line is written only after shell() returned,
        // so a refused or failed start is logged with its real return code.
        // The appended redirection is stripped in _shell_audit() before the
        // metacharacter test.
        if (($this->authOK !== TRUE) || ($this->loginName == '') || ($this->sessionId == '') || ($this->sessionId === '000000000000000000000000000000000000000000000000000000000000000')) {
            $this->_shell_audit("fork", $cmd, $runas, -1, "none");
            return;
        }
        $ret = $this->shell($cmd . ' >/dev/null 2>&1 < /dev/null &', $out, $runas);
        $this->_shell_audit("fork", $cmd, $runas, $ret, "self");
    }

    // descriptions: get an array of access rights
    // returns: an array of access rights in strings
    function getAccessRights() {

        $CI =& get_instance();
        $BX_SESSION = $CI->getBX_SESSION();

        // Get loginName:
        $loginName = $BX_SESSION['loginName'];

        $accessRights = array();

        // No sessionId, no play. Return early:
        if ($BX_SESSION['sessionId'] == '') {
            return $accessRights;
        }

        // include rights specified in uiRights property
        if ($this->loginUser["uiRights"] != "") {
            $accessRights = stringToArray($this->loginUser["uiRights"]);
        }

        // add the list of capabilityGroups AND cce-level capabilities
        if (isset($this->loginUser["capLevels"])) {
            $accessRights = array_merge($accessRights, $this->listAllowed());
        }

        // This catches extra admins:
        $admin_users = posix_getgrnam("admin-users");
        if (is_array($admin_users)) {
            if (in_array($loginName, $admin_users['members'])) {
                $accessRights[] = "serverManage";
            }
        }

        if (is_array($BX_SESSION['loginUser'])) {
            // Reuse loginUser from BX_SESSION if present:
            $user = $BX_SESSION['loginUser'];
            $userShell['enabled'] = $BX_SESSION['userShell'];
        }
        else {
            // If not present, fetch him via CCE:
            $user = $this->cceClient->getObject("User", array("name" => $loginName));
            $userShell = $this->cceClient->get($user['OID'], 'Shell');
        }

        if ($userShell['enabled'] == "1") {
            if (!in_array('shellAccessEnabled', $accessRights)) {
                $accessRights[] = 'shellAccessEnabled';
            }
        }

        if (($loginName == "admin") || ($this->loginUser['systemAdministrator'] == '1')) {
            if (!in_array('admin', $accessRights)) {
                $accessRights[] = "admin";
            }
            if (!in_array('systemAdministrator', $accessRights)) {
                $accessRights[] = "systemAdministrator";
            }            
        }

        if (in_array($loginName, posix_getgrnam("site-adm"))) {
            if (!in_array('siteAdministrator', $accessRights)) {
                $accessRights[] = "siteAdministrator";
            }
        } 

        // An empty right set is never a fact, it is a failure. Say so, otherwise
        // the GUI silently renders without menus and, on pages whose menu entry
        // requires a capability, used to die in MenuChildren().
        if (count($accessRights) == 0) {
            bx_error_log("ServerScriptHelper::getAccessRights(): EMPTY access set for '" . $loginName
                . "' (loginUser=" . (is_array($this->loginUser) ? count($this->loginUser) : 'none')
                . ", systemAdministrator=" . var_export(isset($this->loginUser['systemAdministrator']) ? $this->loginUser['systemAdministrator'] : NULL, TRUE)
                . ", sessionId=" . var_export($BX_SESSION['sessionId'], TRUE) . ")");
        }

        return array_unique(array_values($accessRights));
    }

    // description: get a connected and authenticated CceClient
    // returns: a CceClient object
    function getCceClient() {
        return $this->cceClient;
    }

    // description: get a HtmlComponentFactory object to construct HtmlComponents
    // param: i18nDomain: the I18n domain used for construction
    // param: formAction: the action of the form where HtmlComponents sit in
    // returns: a HtmlComponentFactory object
    //function getHtmlComponentFactory($BxPage, $i18n, $formAction = "") {
    function getHtmlComponentFactory($i18nDomain, $formAction = "") {
        // Please note: With the "$this" at the end we pass the entire ServerScriptHelper object along:
        $factory = new HtmlComponentFactory(array(), $this->getI18n($i18nDomain), $formAction, $this);
        return $factory;
    }


    // description: get the right I18n object
    // param: domain: the domain of the I18n object. Optional
    // param: httpAcceptLanguage: the HTTP_ACCEPT_LANGUAGE header. Optional.
    //     If not supplied, global $HTTP_ACCEPT_LANGUAGE is used
    // returns: an I18n object
    function getI18n($domain = "", $httpAcceptLanguage = "") {
        // use global $HTTP_ACCEPT_LANGUAGE if no $httpAcceptLanguage
        if ($httpAcceptLanguage == "") {
            global $HTTP_ACCEPT_LANGUAGE;
            $httpAcceptLanguage = $HTTP_ACCEPT_LANGUAGE;
        }

        // find locale preference
        $ini_langs = initialize_languages(FALSE);
        $localePreference = $ini_langs['locale'];

        // make key for i18n hash
        $key = "$domain/$localePreference";

        // put new object in hash if necessary
        if (!isset($this->i18n[$key])) {
            $this->i18n[$key] = new I18n($domain, $localePreference);
        }

        return $this->i18n[$key];
    }

    // description: get the preferred locale specified by the logged in user
    //     if "browser" is preferred, locale from HTTP_ACCEPT_LANGUAGE is used
    //     if no locale is preferred, use defaultLocale specified in ui.cfg
    // param: httpAcceptLanguage: the HTTP_ACCEPT_LANGUAGE header. Optional.
    //     global HTTP_ACCEPT_LANGUAGE is used if not supplied
    // returns: a list of locales in string, comma separated
    function getLocalePreference($httpAcceptLanguage = "") {
        $localePreference = $this->loginUser["localePreference"];

        // use defaultLocale in ui.cfg if user do not have preference
        if ($localePreference == "") {
            $system = new System();
            return $system->getConfig("defaultLocale");
        }

        // return what the user specified
        if ($localePreference != "browser") {
            return $localePreference;
        }

        // use global HTTP_ACCEPT_LANGUAGE if it is not supplied
        if ($httpAcceptLanguage == "") {
            global $HTTP_ACCEPT_LANGUAGE;
            $httpAcceptLanguage = $HTTP_ACCEPT_LANGUAGE;
        }

        // use defaultLocale in ui.cfg as default if preference is "browser" and
        // HTTP accept language is empty
        if ($httpAcceptLanguage == "") {
            $system = new System();
            return $system->getConfig("defaultLocale");
        }

        // For HTTP_ACCEPT_LANGUAGE, IE gives something like "en", "en,ja",
        // "sq,ja;q=0.7,en-us;q=0.3" or "ja,en-us;q=0.5"
        // NN gives something like "en", "en, ja"
        // preferrence is from left to right

        // remove all spaces
        $httpAcceptLanguage = str_replace(" ", "", $httpAcceptLanguage);

        $locales = explode(",", $httpAcceptLanguage);
        $httpAcceptLanguage = "";
        for ($i = 0; $i < count($locales); $i++) {
            $locale = $locales[$i];

            // remove all the q stuff because IE already sorted the entries
            $index = strpos($locale, ";");
            if ($index) {
                $locale = substr($locale, 0, $index);
            }
            // make country code uppercase
            if (strlen($locale) > 3) {
                $locale = substr($locale, 0, 3).strtoupper(substr($locale, 3, strlen($locale)-3));
            }
            if ($i > 0) {
                $httpAcceptLanguage .= ",";
            }
            $httpAcceptLanguage .= $locale;
        }

        $httpAcceptLanguage = str_replace("-", "_", $httpAcceptLanguage);

        return $httpAcceptLanguage;
    }

    // description: get the name of the logged in user
    // returns: login name in string
    function getLoginName() {
        return $this->loginName;
    }

    // description: get the style preferred by the logged in user
    //     if user has no preference or if the preference is not available,
    //     use any style available on the system
    // returns: style ID in string
    function getStylePreference() {
        $preference = $this->loginUser["stylePreference"];

        if (!is_object($this->stylist)) {
            $this->stylist = new Stylist();
        }
        $styleIds = $this->stylist->getAllResourceIds();

        // very bad error if the system has no style
        if (count($styleIds) == 0) {
            $err = "Error: No style available on the system.";
            print($err);
            self::debug_log($err, 0);
            exit();
        }

        $product = $this->getProductCode();
        $this->isMonterey = preg_match("/35[0-9][0-9]R/", $product);

        // use preference if it is available
        // then use trueBlue if it is available
        // otherwise, use any style available
        if (in_array($preference, $styleIds)) {
            return $preference;
        }
        elseif ($this->isMonterey && in_array("classic", $styleIds)) {
            return "classic";
        }
        elseif (in_array("BlueOnyx", $styleIds)) {
            return "BlueOnyx";
        }
        else {
            return $styleIds[0];
        }
    }

    // description: get the stylist who gives right styles according to the
    //     style preference of the logged in user
    // returns: a Stylist object
    function getStylist($styleId="") {
        $this->stylist = new Stylist($styleId);

        // get style preference
        $style = $this->getStylePreference();

        // each style has its own i18n domain
        $i18n = $this->getI18n($style);

        // get locale
        $locales = $i18n->getLocales();
        $locale = (count($locales) > 0) ? $locales[0] : "";

        // set style resource
        $this->stylist->setResource($style, $locale);

        return $this->stylist;
    }

    // description: get the HTML page to be printed out by UI page handlers
    // param: returnUrl: the URL the handler returns to. Optional
    // param: errors: an array of Error objects for errors occured within the
    //     handler. Optional
    function toHandlerHtml($returnUrl = "", $errors = array(), $preserveData = true, $BxPage = false) {
        $onLoad = '';
        $CI =& get_instance();
        $BX_SESSION = $CI->getBX_SESSION();

        // see if the post vars should be passed down
        if (count($errors) > 0) {
            // try to maintain as little overhead as possible by only adding stuff that is absolutely needed
            $post_vars_html = "<FORM METHOD=\"POST\" ENCTYPE=\"multipart/form-data\" ACTION=\"$returnUrl\">\n";
           
            // serialize the errors array, to preserve all data for field marking
            // We use json_encode (safe) which produces no objects. The consumer
            // side handles both JSON and legacy PHP serialized data.
            $post_vars_html .= "<INPUT TYPE=\"HIDDEN\" NAME=\"_serialized_errors\" VALUE=\"" . urlencode(json_encode($errors)) . "\">\n";

            $form_data = $BxPage->getGETPOST('POST');
            foreach ($form_data as $var => $value) {
                // just pass through all values and assume the other side knows what to do
                $post_vars_html .= "<INPUT TYPE=\"HIDDEN\" NAME=\"$var\" VALUE=\"$value\">\n";
            }

            $csrf = array(
                    'name' => $BX_SESSION['csrf_token_name'],
                    'hash' => $BX_SESSION['csrf_cookie_name']
            );

            $csrf_cookie_name = '';
            if (isset($_COOKIE['BlueOnyx_CSRF_cookie'])) {
              $csrf_cookie_name = $_COOKIE['BlueOnyx_CSRF_cookie'];
            }
            
            $post_vars_html .= "<input type=\"hidden\" name=\"" . $csrf['name'] . "\" value=\"" . $csrf_cookie_name . "\" />";
            $post_vars_html .= "</FORM>\n";

            $onLoad = "document.forms[0].submit();";
        }
        else {
            $post_vars_html = '';
        }

        $onLoad .= (count($errors) == 0) ? "flow_success = true;" : "flow_success = false;";

        if (!headers_sent())
            header("cache-control: no-cache");

        /*
         * make sure the encoding is correct otherwise, if we aren't preserving
         * data, japanese strings may be corrupted, because the browser gets
         * confused.
         */
        $i18n = $this->getI18n();
        $encoding = $i18n->getProperty('encoding', 'palette');

        $CI =& get_instance();
        $ini_langs = initialize_languages(FALSE);

        $encoding = $ini_langs['charset'];

        if ($encoding != 'none') {
            $encoding = "; charset=$encoding";
        }
        else {
            $encoding = '';
        }
        return "
            <HTML>
            <HEAD>
            <META HTTP-EQUIV=\"Content-type\" CONTENT=\"text/html$encoding\">
            <META HTTP-EQUIV=\"expires\" CONTENT=\"-1\">
            <META HTTP-EQUIV=\"Pragma\" CONTENT=\"no-cache\">
            </HEAD>
            <BODY onLoad=\"$onLoad\">
            $post_vars_html
            </BODY>
            </HTML>
            ";
    }

    /* description: Given a style name and a javascript method, generate
                    style information based on properties and target. 
               This method makes at least these, ahem, assumptions:
               - all style properties beginning with "background" will be handled
                 by the toBackgroundStyle method of Style.php
               - all style properties  beginning with "font" will be handled by
                 the toTextStyle method of Style.php
               - if useTarget is true (default), the property name passed to javascript 
                 method consists of property name + Target (uppercase first char on target). 
                 This is bad but at least consistent
      returns:     Javascript style text in a string
      uses:      Use this method when you have a style with n targets so that you don't
                  need to hard code your targets. You can add new targets just by adding 
                  them to the style file.
      params: 
        styleName - name of a style (e.g. 'info')
        jsMethod  - name of javascript method to call with the style info
        useTarget - construct js property name using property name and target (eg 'nextIconHelp')
      
    */            
    function getStyleJavascript($styleName, $jsMethod, $useTarget=true) {

        $stylist = $this->getStylist();
        $style = $stylist->getStyle($styleName);
        $properties = $style->getPropertyIds();   

        while (list(,$P) = each($properties)) {

            list($name, $target) = $P;
            //construct js property name using property name and target
            $Utarget = $useTarget ? ucfirst ($target) : ""; 

            $prop = $name . $Utarget; 
            $text = "";
             
            // Get the style text
            switch(true) {
                case strpos($name, "background") === 0:   // is 0 and is same type (ie not false).
                    // We do bg style based on target, so only do it once for each target
                    if (!(${$target ."bgStyle"})) {
                        $text = $style->toBackgroundStyle($target);
                        $prop = "backgroundStyle$Utarget";
                        ${$target . "bgStyle"} = true; // flag for this target
                    }
                break;
                
                case strpos($name, "font") === 0:   // is 0 and is same type (ie not false).
                    // We do text style based on target, so only do it once for each target
                    if( !(${$target ."textStyle"})) {
                        $text = $style->toTextStyle($target);
                        $prop = "textStyle$Utarget";
                        ${$target . "textStyle"} = true; // flag for this target
                    }
                break;
                            
                default:
                    $text = $style->getProperty($name, $target);
             }
             
            // put the style together
            if ($text) {
                $result .= "$jsMethod(\"$prop\", \"$text\");\n";
            }
        }
        return $result;
    }


    // description: get Javascript to set style for collapsible list
    // returns: Javascript in string
    function getCListStyleJavascript() {
        $stylist = $this->getStylist();
        $style = $stylist->getStyle("collapsibleList");

        $properties = array(
            "aLinkColor" => $style->getProperty("aLinkColor"),
            "backgroundStyleListNear" => $style->toBackgroundStyle("listNear"),
            "backgroundStyleListNormal" => $style->toBackgroundStyle("listNormal"),
            "backgroundStyleListSelected" => $style->toBackgroundStyle("listSelected"),
            "backgroundStylePage" => $style->toBackgroundStyle("page"),
            "borderColor" => $style->getProperty("borderColor"),
            "borderThickness" => $style->getProperty("borderThickness"),
            "collapsedIcon" => $style->getProperty("collapsedIcon"),
            "dividerImage" => $style->getProperty("dividerImage"),
            "expandedIcon" => $style->getProperty("expandedIcon"),
            "selectedIcon" => $style->getProperty("selectedIcon"),
            "unselectedIcon" => $style->getProperty("unselectedIcon"),
            "textStyleNear" => $style->toTextStyle("near"),
            "textStyleNormal" => $style->toTextStyle("normal"),
            "textStyleSelected" => $style->toTextStyle("selected"),
            "width" => $style->getProperty("width")
        );

        $keys = array_keys($properties);
        for ($i = 0; $i < count($keys); $i++) {
            $result .= "top.code.cList_setStyle(\"".$keys[$i]."\", \"".$properties[$keys[$i]]."\");\n";
        }
        return $result;
    }

    // description: get Javascript to set style for flow navigation
    // returns: Javascript in string
    function getFlowControlStyleJavascript() {
        $stylist = $this->getStylist();
        $style = $stylist->getStyle("flowControl");

        $properties = array(
            "controlBackgroundStyle" => $style->toBackgroundStyle(),
            "backImage" => $style->getProperty("backImage"),
            "backImageDisabled" => $style->getProperty("backImageDisabled"),
            "finishImage" => $style->getProperty("finishImage"),
            "finishImageDisabled" => $style->getProperty("finishImageDisabled"),
            "nextImage" => $style->getProperty("nextImage"),
            "nextImageDisabled" => $style->getProperty("nextImageDisabled"),
        );

        $keys = array_keys($properties);
        for ($i = 0; $i < count($keys); $i++) {
            $result .= "top.code.flow_setStyle(\"".$keys[$i]."\", \"".$properties[$keys[$i]]."\");\n";
        }
        return $result;
    }

    // description: get Javascript to set style for info
    // returns: Javascript in string
    function getInfoStyleJavascript() {
        return($this->getStyleJavascript("info", "top.code.info_setStyle"));
    }

    // description: get Javascript to set style for tab
    // returns: Javascript in string
    function getTabStyleJavascript() {
        $stylist = $this->getStylist();
        $style = $stylist->getStyle("tab");

        $properties = array(
            "aLinkColor" => $style->getProperty("aLinkColor"),
            "backgroundStyle" => $style->toBackgroundStyle(),
            "logo" => $style->getProperty("logo"),
            "logoutImage" => $style->getProperty("logoutImage"),
            "monitorOffImage" => $style->getProperty("monitorOffImage"),
            "monitorOnImage" => $style->getProperty("monitorOnImage"),
            "selectedImageLeft" => $style->getProperty("selectedImageLeft"),
            "selectedImageRight" => $style->getProperty("selectedImageRight"),
            "selectedImageFill" => $style->getProperty("selectedImageFill"),
            "textStyleSelected" => $style->toBackgroundStyle("selected").$style->toTextStyle("selected"),
            "textStyleUnselected" => $style->toBackgroundStyle("unselected").$style->toTextStyle("unselected"),
            "top" => $style->getProperty("top"),
            "unselectedImageLeft" => $style->getProperty("unselectedImageLeft"),
            "unselectedImageRight" => $style->getProperty("unselectedImageRight"),
            "unselectedImageFill" => $style->getProperty("unselectedImageFill"),
            "updateOffImage" => $style->getProperty("updateOffImage"),
            "updateOnImage" => $style->getProperty("updateOnImage"),
            "manualOffImage" => $style->getProperty("manualOffImage")
        );

        $keys = array_keys($properties);
        for ($i = 0; $i < count($keys); $i++) {
            $result .= "top.code.tab_setStyle(\"".$keys[$i]."\", \"".$properties[$keys[$i]]."\");\n";
        }
        return $result;
    }

    // description: get Javascript to set style for title
    // returns: Javascript in string
    function getTitleStyleJavascript() {
        $stylist = $this->getStylist();
        $style = $stylist->getStyle("title");

        $properties = array(
            "backgroundStyle" => $style->toBackgroundStyle(),
            "descriptionStyle" => $style->toTextStyle("description"),
            "logo" => $style->getProperty("logo"),
            "titleStyle" => $style->toTextStyle("title"),
        );

        $keys = array_keys($properties);
        for($i = 0; $i < count($keys); $i++) {
            $result .= "top.code.title_setStyle(\"".$keys[$i]."\", \"".$properties[$keys[$i]]."\");\n";
        }
        return $result;
    }

    function hasCCE() {
        return TRUE;
    }

    // this should not be used outside this class
    function getProductCode() {
        //Get product info 
        $build_file = "/etc/build";
        $BUILD_FILE = fopen($build_file, "r");
        $buildtext = fread($BUILD_FILE,filesize($build_file)); 
        fclose($BUILD_FILE);
        if (preg_match("/for a ([A-Za-z0-9\-]+) in/", $buildtext, $regs)) {
            $product = $regs[1];
        }
        return $product;
    }

    // unserialize and return the array of Error objects from the
    // handler page
    // Uses safe_deserialize() (tries JSON first, falls back to
    // allowed_classes=false) to prevent PHP Object Injection.
    function &getErrors() {
        global $_serialized_errors;
        $errors = array();

        // handle serialized errors if present
        if(isset($_serialized_errors)) {
            $errors = safe_deserialize(urldecode($_serialized_errors));
        }
        return $errors;
    }

    // description: get a list of all the capabilities the given user has
    // param: the oid of the user to check (defaults: current)
    // returns: a list of all the capabilities the current user has
    public function listAllowed($oid = -1) {
        if ($oid == -1) {
            $currentuser = 1;
            $oid = $this->loginUser["OID"];
        }

        if (!isset($this->_listAllowed[$oid])) {
            $this->_listAllowed[$oid] = TRUE;
        }

        if (is_array($this->_listAllowed[$oid])) {
            return $this->_listAllowed[$oid];
        }

        $ret = array();
        // get all the capLevels and expand them.
        if ($oid != '-1') {
            $uirights = stringToArray($this->loginUser["uiRights"]);
            if ((in_array("systemAdministrator", $uirights)) || ($this->loginUser["systemAdministrator"])) {
                // I am god, so I get ALL the capgroups :)
                $groups = $this->getAllCapabilityGroups();
                $caplevels = array();
                foreach($groups as $groupkey=>$groupval) {
                    $caplevels[] = $groupkey;
                }
            } 
            else { // get the capLevels from this user 
                $caplevels = stringToArray($this->loginUser["capLevels"]);
            }
        } 
        else { // i'm asking about another user, so I say what I can about them.
            $user = $this->cceClient->get($oid);
            $caplevels = stringToArray($user["capLevels"]);
        } 

        $returnCap = array();
        $tempCapWorker = $this->getAllCapabilityGroups();

        foreach ($caplevels as $key => $capName) {
            foreach ($tempCapWorker as $capA => $capContend) {
                if ($capContend['CLASS'] == "CapabilityGroup") {
                    if ($capContend['name'] == $capName) {
                        if (!in_array($capName, $returnCap)) {
                            $returnCap[] = $capName;
                        }
                        $tmpreturnCap = scalar_to_array($capContend['capabilities']);
                        foreach ($tmpreturnCap as $key => $value) {
                            if (!in_array($value, $returnCap)) {
                                $returnCap[] = $value;
                            }
                        }
                    }
                    else {
                        if (!in_array($capName, $returnCap)) {
                            $returnCap[] = $capName;
                        }
                    }
                }
            }
        }

        // New method via CI 'BX_SESSION':
        $CI =& get_instance();
        $BX_SESSION = $CI->getBX_SESSION();
        if ($BX_SESSION['userShell'] == "1") {
            $returnCap[] = 'shellAccessEnabled';
        }

        // Remove blank entries, make unique and store:
        $returnCap = array_filter(array_unique($returnCap));
        // Only remember the result when the capability groups were read
        // completely. Otherwise a later call in the same request must be able to
        // recompute it - CCEd may be back a second later.
        if (($this->_listAllowed[$oid] == TRUE) && ($this->groups_complete)) {
            $this->_listAllowed[$oid] = $returnCap;
        }

        return $returnCap;
    }

    // description: checks to see if a user is granted the given capability.
    // param: the name of the CapabilityGroup or CCE-Level capability to check
    // param: the user to check for (default: current)
    // returns: true if the current user has this capability, false otherwise

    function getAllowed($capName, $oid = -1) {
        // this is quicker besides systemAdministrator should be
        // able to view everything whether there is a capability group
        // or not
        $currentuser = 0;
        if ($oid == -1) {
            $currentuser = 1;
            if (isset($this->loginUser["OID"])) {
                $oid = $this->loginUser["OID"];
            }
            else {
                // No loginUser? Then we have no rights!
                return 0;
            }
        }

        if (($currentuser == 1) && ($this->loginUser['systemAdministrator'])) {
            // We want to know the caps for the current users. AND that user is
            // 'systemAdministrator'. Spare the trouble and return a fast 'yes':
            return 1;
        }

        if ((!$this->loginUser['systemAdministrator']) && ($oid == -1) && ($capName == 'adminUser')) { 
            // Fast 'no' to the question for 'adminUser', because we simply aren't.
            // Do not get get confused here. Resellers are 'adminUser', but we do
            // NOT treat them as such unless they also have the 'systemAdministrator'
            // flag. Without that flag, we do not rate them as 'adminUser':
            return 0;
        }

        $caps = $this->listAllowed($oid);
        if (in_array($capName, $caps)) {
            return 1;
        }
        else {
            return 0;
        }
        return 0;
    }

    // description: checks to see if a user is in a certain group or a reseller of it.
    // param: the group of the User/Vsite to check
    // param: the user to check for (default: current)
    // returns: true if the current user has this capability, false otherwise

    function getGroup($group, $oid = -1) {
        if ($oid == -1) {
            $currentuser = 1;
            $oid = $this->loginUser["OID"];
        }
        // Find out if the Group exists:
        $site = $this->cceClient->getObject('Vsite', array('name' => $group));
        if (!isset($site['fqdn'])) {
            // Group doesn't exist. So we fail right here:
            return 0;
        }
        if ($this->loginUser['systemAdministrator']) {
            // Fast 'yes' to all rights, because we are system administrator:
            return 1;
        }
        // Check if this user belongs to the given group OR is Reseller of this group:
        if (($this->loginUser['site'] == $group) || ($this->getReseller($group))) {
            // This user is listed as 'createdUser', so we return yes:
            return 1;
        }
        return 0;
    }

    // description: checks to see if a user is systemAdministrator, siteAdmin 
    // or a reseller of a group and if the group exists.
    // param: the group of the User/Vsite to check
    // param: the user to check for (default: current)
    // returns: true if the current user has this capability, false otherwise

    function getGroupAdmin($group, $oid = -1) {

        if (!isset($this->loginUser["OID"])) {
            $CI =& get_instance();
            $uri = $CI->bx_get_gui_url();
            self::debug_log("ServerScriptHelper.getGroupAdmin(): Have no \$this->loginUser[\"OID\"]! Redirect to ". $uri['expired']);
            @session()->destroy();
            $data['expired_url'] = $uri['expired'];
            session()->set($data);
            header('Location: ' . $uri['expired']);
            exit;
        }

        if ($oid == -1) {
            $currentuser = 1;
            $oid = $this->loginUser["OID"];
        }

        if ($this->loginUser['systemAdministrator']) {
            // Fast 'yes' to all rights, because we are system administrator:
            return 1;
        }

        // Find out if the Group exists:
        $site = $this->cceClient->getObject('Vsite', array('name' => $group));
        if (!isset($site['fqdn'])) {
            // Group doesn't exist. So we fail right here:
            return 0;
        }
        // Check if this user is Reseller of this group:
        if (($this->loginUser['site'] == "") && ($this->getReseller($group) == "1")) {
            // This is a reseller (has no group) and can manage the specified group as Reseller.
            return 1;
        }
        // Check if this user belongs to this group and is siteAdmin of this group:
        if (($this->loginUser['site'] == $group) && ($this->getSiteAdmin($group))) {
            // This user belongs to this group and is siteAdmin OR Reseller.
            return 1;
        }
        return 0;
    }

    // description: checks to see if a user is a reseller (createdUser) of a 
    // given Vsite group.
    // param: the group of the Vsite to check
    // param: the user to check for (default: current)
    // returns: true if the current user has this capability, false otherwise

    function getReseller($group, $oid = -1) {
        if ($oid == -1) {
            $currentuser = 1;
            $oid = $this->loginUser["OID"];
        }
        // Find out if the Group exists:
        $site = $this->cceClient->getObject('Vsite', array('name' => $group));
        if (!isset($site['fqdn'])) {
            // Group doesn't exist. So we fail right here:
            return 0;
        }
        if ($this->loginUser['systemAdministrator']) {
            // Fast 'yes' to all rights, because we are system administrator:
            return 1;
        }
        // Check Vsite's 'createdUser':
        if ($site['createdUser'] == $this->loginUser['name']) {
            // This user is listed as 'createdUser', so we return yes:
            return 1;
        }
        return 0;
    }

    // description: checks to see if a user is a siteAdmin of a given Vsite group.
    // param: the group of the Vsite to check
    // param: the user to check for (default: current)
    // returns: true if the current user has this capability, false otherwise

    function getSiteAdmin($group, $oid = -1) {
        if ($oid == -1) {
            $currentuser = 1;
            $oid = $this->loginUser["OID"];
        }
        // Find out if the Group exists:
        $site = $this->cceClient->getObject('Vsite', array('name' => $group));
        if (!isset($site['fqdn'])) {
            // Group doesn't exist. So we fail right here:
            return 0;
        }
        if ($this->loginUser['systemAdministrator']) {
            // Fast 'yes' to all rights, because we are system administrator:
            return 1;
        }
        // Check if this user belongs to the given group:
        if (($this->loginUser['site'] == $group) && ($this->getAllowed('siteAdmin'))) {
            // This user is listed as 'createdUser', so we return yes:
            return 1;
        }
        else {
            // He might be a siteAdmin elsewhere, but sure not here.
            return 0;
        }
        // Check if this user has the capability 'siteAdmin':
        $caps = $this->listAllowed($oid);
        if (in_array('siteAdmin', $caps)) {
            return 1;
        }
        return 0;
    }

    function debug_log ($msg) {
        if ($this->debugActive) {
            bx_error_log($msg);
        }
    }

    function reset_cache() {
        $CI =& get_instance();
        $BX_SESSION = $CI->getBX_SESSION();
        self::debug_log("reset_cache: via ServerScriptHelper");
        $capabilityGroups_file_name = "/usr/sausalito/capcache/$this->loginName" . "_capabilityGroups";
        if (is_file($capabilityGroups_file_name)) {
            system("rm -f $capabilityGroups_file_name");
        }
    }

    // description: returns an array of ALL the capabilityGroups
    function getAllCapabilityGroups() {

        $enable_ACL_Cache = TRUE;

        $CI =& get_instance();
        $BX_SESSION = $CI->getBX_SESSION();

        self::debug_log("getAllCapabilityGroups: via ServerScriptHelper");

        $loginName = (isset($BX_SESSION['loginName']) && $BX_SESSION['loginName'] != '') ? $BX_SESSION['loginName'] : $this->loginName;

        if (isset($this->_gotAllCapabilityGroups)) {
            self::debug_log("getAllCapabilityGroups: From memory");
            return $this->capabilityGroups;
        }

        // Which CapabilityGroups exist *right now*. Doubles as the cache's
        // validation key: a snapshot taken while the CCEd constructors were still
        // creating those groups has a different OID set and gets rebuilt instead
        // of being trusted.
        $cce =& $this->cceClient;
        $oids = array();
        try {
            $oids = (array)$cce->find("CapabilityGroup");
        }
        catch (\Throwable $e) {
            $oids = array();
        }

        // Conditions (a) System object missing and (b) license not accepted:
        // neither trust nor write the on-disk cache in that window. If the
        // helper is not installed at all, behave as if we were always in that
        // window: full run on every request, no caching, no fatal.
        $have_cache = class_exists('CapCache', FALSE);
        $setup_window = $have_cache ? CapCache::setupWindow($cce) : TRUE;

        if ($have_cache && (!$setup_window) && ($enable_ACL_Cache === TRUE)) {
            $cached_groups = CapCache::load($loginName, $oids);
            if (is_array($cached_groups)) {
                $this->capabilityGroups = $cached_groups;
                $this->_gotAllCapabilityGroups = 1;
                // A cache that was validated against the current OID set counts
                // as complete - incomplete snapshots are never written any more.
                $this->groups_complete = TRUE;
                return $this->capabilityGroups;
            }
            self::debug_log("getAllCapabilityGroups: cache stale, incomplete or missing - Full run");
        }
        else {
            self::debug_log("getAllCapabilityGroups: setup window - cache bypassed, Full run");
        }

        $timer = timer();
        timer('ServerScriptHelper CapabilityGroup Fetch');

        $totalNumOIDs = count($oids);
        $oid_list = json_encode($oids);

        $ret = $this->shell("/usr/sausalito/sbin/external_cce_get.pl --oid $oid_list", $output, 'root', $BX_SESSION['sessionId']);

        // Check if the script call worked:
        $fallback_to_direct_cce = '0';
        if ($ret != 0) {
            // Failed!
            $fallback_to_direct_cce = '1';
        }

        // Read the groups. CCEd can vanish mid-request - it gets restarted right
        // after the constructors finish, which is exactly when the wizard hands
        // over to the GUI - so every single read has to be checked: an
        // unchecked $obj['name'] on false is a hard 500 in PHP 8.
        // Track which groups were really read - by name, not by counting read
        // attempts. When both paths run for the same OID a counter would count
        // that group twice and could hide a gap.
        $read_groups = array();

        if ($fallback_to_direct_cce == '0') {
            // Use JSON results:
            $JSON_OBJECTS = json_decode($output, true);
            if (is_array($JSON_OBJECTS)) {
                foreach ($JSON_OBJECTS as $oid) {
                    if ((!is_array($oid)) || (!isset($oid['OBJECT'])) || (!is_array($oid['OBJECT'])) || (!isset($oid['OBJECT']['name']))) {
                        continue;
                    }
                    // Get CapabilityGroup settings:
                    $this->getCapabilityGroup($oid['OBJECT']['name'], $oid['OBJECT']);
                    $read_groups[$oid['OBJECT']['name']] = TRUE;
                }
            }
            if (count($read_groups) < count($oids)) {
                // The external fetch came back short. Top it up the direct way
                // instead of throwing the partial result away.
                $fallback_to_direct_cce = '1';
            }
        }

        if ($fallback_to_direct_cce != '0') {
            // Use PHP-CCE instead:
            foreach($oids as $oid) {
                $obj = $cce->get($oid);
                if ((!is_array($obj)) || (!isset($obj['name']))) {
                    continue;
                }
                $this->getCapabilityGroup($obj['name'], $obj);
                $read_groups[$obj['name']] = TRUE;
            }
        }

        // The expected count comes from CCE itself (find CapabilityGroup), so
        // groups added by an update or a shop module are included automatically:
        // they raise the bar here and they change the OID set the cache is
        // validated against. Nothing is hardcoded. An empty OID list means CCE
        // could not be asked at all - that is never "complete".
        if ((count($oids) == 0) || (count($read_groups) < count($oids))) {
            // CCEd is gone or still coming up - or it answered only part of the
            // set. Do not mark this as loaded and do not cache it: a partial read
            // stored together with the full OID list would look valid forever.
            //
            // Before giving up entirely, fall back to the last snapshot on disk.
            // It may be older than the TTL and its OID set may differ, but a
            // slightly outdated right set is far better than none at all: an empty
            // $access list strips the whole menu and sends the operator into wrong
            // branches. Only the format version is checked, so a snapshot written
            // by an older build is still refused.
            if ($have_cache) {
                $stale = CapCache::loadStale($loginName);
                if (is_array($stale) && (count($stale) > 0)) {
                    bx_error_log("getAllCapabilityGroups: read " . count($read_groups) . " of " . count($oids) . " CapabilityGroups (CCEd restarting?) - falling back to the stale snapshot on disk (" . count($stale) . " groups)");
                    $this->capabilityGroups = $stale;
                    $this->groups_complete = TRUE;
                    return $this->capabilityGroups;
                }
            }
            self::debug_log("getAllCapabilityGroups: read " . count($read_groups) . " of " . count($oids) . " CapabilityGroups (CCEd restarting?) - not complete, nothing cached, retry left open");
            return $this->capabilityGroups;
        }

        // Every group that CCE reported was read. Only now is this complete.
        $this->groups_complete = TRUE;

        timer('ServerScriptHelper CapabilityGroup Fetch');
        $this->_gotAllCapabilityGroups = 1;

        // Store the snapshot - but never one we cannot trust:
        if (($enable_ACL_Cache === TRUE) && $have_cache) {
            if ($setup_window) {
                // Constructor window: whatever exists right now may still be
                // incomplete, so nothing is persisted.
                CapCache::drop($loginName);
            }
            elseif (($loginName === 'admin') && (!isset($this->capabilityGroups['adminUser']))) {
                // (c) Never persist a snapshot that cannot even resolve the
                // factory admin's adminUser capability.
                CapCache::drop($loginName);
                self::debug_log("getAllCapabilityGroups: refusing to cache incomplete capability groups for 'admin' (adminUser missing)");
            }
            elseif (!CapCache::save($loginName, $this->capabilityGroups, $oids)) {
                CapCache::drop($loginName);
            }
        }
        return $this->capabilityGroups;
    }
    // description: TRUE when every CapabilityGroup that CCE reported was really
    // read. A FALSE here means "permissions unknown", never "no permissions".
    public function capabilityGroupsComplete() {
        return $this->groups_complete;
    }

    // description: returns an array of all the declared cce-level capabilities
    function getAllCapabilities() {
        self::debug_log("getAllCapabilities: via ServerScriptHelper");
        if (count($this->capabilities)) {
           return ($this->capabilities); 
        }
        $this->capabilities = $this->cceClient->names("Capabilities");
        return $this->capabilities;
    }

    // description:  gets the capabilityGroup and caches it
    function &getCapabilityGroup($capName, $data = null) {
        self::debug_log("getCapabilityGroup: via ServerScriptHelper");

        if ($data) {
            // we are given the data to cache.
            $this->capabilityGroups[$capName] = $data;
            return $this->capabilityGroups[$capName];
        }
        // check if we already checked and couldn't find this capname
        if (isset($this->capabilityGroups[$capName])) {
            if (isset($this->notCapabilityGroups[$capName]) || ($this->capabilityGroups[$capName]==null && $this->_gotAllCapabilityGroups)) {
               return null;
            }
        }
        $cce = $this->cceClient;
        if (isset($this->capabilityGroups[$capName])) {
            if ($this->capabilityGroups[$capName]!=null) {
               return $this->capabilityGroups[$capName];
            }
        }
        if (($group = $this->cceClient->getObject("CapabilityGroup", array("name"=>$capName)))!=null) {
            $this->capabilityGroups[$capName] = $group;
            return $this->capabilityGroups[$capName];
        }
        $this->notCapabilityGroups[$capName] = 1;
        $null = "NULL";
        return $null;
    } 


    function getGlobalCapabilitiesObject($cce = null) {

        $cap_file_name = "/usr/sausalito/capcache/$this->loginName" . "_cap";
        self::debug_log("getGlobalCapabilitiesObject: via ServerScriptHelper");

        if (is_file($cap_file_name)) {
            $cap_file_data = read_file($cap_file_name);
            $this->CAPABILITIESGLOBALOBJECT = json_decode($cap_file_data, true);
        }

        if (is_array($this->CAPABILITIESGLOBALOBJECT)) {
            self::debug_log("getGlobalCapabilitiesObject: from File");
            return $this->CAPABILITIESGLOBALOBJECT;
        }
        else {
            self::debug_log("getGlobalCapabilitiesObject: full run");
            $this->CAPABILITIESGLOBALOBJECT = new Capabilities($cce);

            // Store temporary file:
            $cap_file_data = json_encode($this->CAPABILITIESGLOBALOBJECT);

            if (!write_file($cap_file_name, $cap_file_data)) {
                system("rm -f $cap_file_name");
            }
            return $this->CAPABILITIESGLOBALOBJECT;
        }
    }

    function Capabilities($cce = NULL, $loginName = NULL, $sessionId = NULL) {

        self::debug_log("Capabilities: via ServerScriptHelper");

        if ($cce != NULL) {
           $this->cceClient =& $cce;
        }
        else {
            $this->cceClient = new CceClient();
            // FIXME check connect and authkey for failure
            $this->cceClient->connect();
            $this->cceClient->authkey($loginName, $sessionId);
            $this->myCce = 1;
        }

        // New method via CI 'BX_SESSION':
        $CI =& get_instance();
        $BX_SESSION = $CI->getBX_SESSION();
        $userCap = $BX_SESSION['loginUser'];
        $iam = $userCap['OID'];
        $this->loginUser = $userCap;

        $this->capabilityGroups = array();
        $this->capabilities = array();
        $this->notCapabilityGroups = array();
        $this->_listAllowed = array();
        $this->_debug = false;

        // this makes us get all the capgroup stuff right away, making CCE not 
        // to worry about pulling capgroups out by indexed names
        $this->getAllCapabilityGroups();
        $this->getAllCapabilities();
        $this->listAllowed();
    }

    function setDebug($DEBUG = "") {
        $this->DEBUG = $DEBUG;
    }

    function getDebug() {
        return $this->DEBUG;
    }
}

/*
Copyright (c) 2008-2026 Michael Stauber, SOLARSPEED.NET
Copyright (c) 2008-2026 Team BlueOnyx, BLUEONYX.IT
Copyright (c) 2003 Sun Microsystems, Inc. 
All Rights Reserved.

1. Redistributions of source code must retain the above copyright 
   notice, this list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright 
   notice, this list of conditions and the following disclaimer in 
   the documentation and/or other materials provided with the 
   distribution.

3. Neither the name of the copyright holder nor the names of its 
   contributors may be used to endorse or promote products derived 
   from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS 
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT 
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS 
FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE 
COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, 
INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, 
BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; 
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER 
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT 
LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN 
ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE 
POSSIBILITY OF SUCH DAMAGE.

You acknowledge that this software is not designed or intended for 
use in the design, construction, operation or maintenance of any 
nuclear facility.

*/
?>
