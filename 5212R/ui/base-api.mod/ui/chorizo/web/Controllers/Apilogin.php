<?php 
namespace Api\Controllers;
use App\Controllers\BaseController;
include_once("I18n.php");
use I18n;
use ServerScriptHelper;

class Apilogin extends BaseController {
    /**
     * Constructor.
     *
     */
    public function __construct() {
        
    }

    /**
     * Index Page for this controller and slimmed down API-login page to the GUI.
     * 
     * Note: This doesn't show the login form. It accepts POST requests of UN/PW/URL
     * if the API is enabled. Otherwise it logs errors and redirects to /login.
     */

    // XSS cleaner. 
    //
    // Please note: The regexp are taken from basetypes.schema for the corresponding inputs and conform 
    // with what CODB would accept in the fields 'username' and 'password'.
    public function xssafeLogin($data, $encoding='UTF-8', $type='') {
        if ($type == 'username_field') {
            if (!preg_match('/^[A-Za-z0-9\._-]+$/', $data)) {
                $data = '';
                return $data;
            }
            else {
                return $data;
            }
        }
        elseif ($type == 'password_field') {
            if (!preg_match('/^[^\001-\037\042\177]{6,32}$/', $data)) {
                $data = '';
                return $data;
            }
            else {
                return $data;
            }
        }
        else {
            return htmlspecialchars($data,ENT_QUOTES | ENT_HTML401,$encoding);
        }
    }

    public function index() {

        $CI =& get_instance();

        if ($this->request->getMethod() == 'POST') {
            bx_error_log("Apilogin.php: login() with POST data.");
        }
        else {
            bx_error_log("Apilogin.php: login() without POST data.");
        }

        // Set up I18n:
        $i18n = new I18n("base-alpine", $CI->getBX_Locale());
        $System = $CI->getSystem();

        $servername = $System['hostname'] . '.' . $System['domainname'];

        // Strip out the :444 or :81 from the hostname - if present:
        if (preg_match('/:/', $servername)) {
            $hn_pieces = explode(":", $servername);
            $servername = $hn_pieces[0];
        }

        // Get URI string:
        $request = \Config\Services::request();
        $get_uri_string = (string) $request->getPath();

        // URI string extraction:
        $uri_elements = mb_split("\/", $get_uri_string);

        $form_data = $this->request->getPost();
        $get_form_data = $this->request->getGet();

        // locale and charset setup:
        $ini_langs = initialize_languages(TRUE);
        $locale = $ini_langs['locale'];
        $charset = $ini_langs['charset'];

        // Set cookie for locale if we do NOT have one yet. This HAS to be done here, as the entire
        // i18n she-bang heavily depends on it. 
        setcookie("locale", $locale, "0", "/");

        // Get the IP address of the user accessing the GUI:
        $userip = $_SERVER["REMOTE_ADDR"];

        if (!isset($i18n)) {
            $i18n = new I18n("base-alpine", $locale);
        }

        // If we have form data, we sanitize it:
        $attributes = array();
        $ignore_attributes = array();
        if ($this->request->getPost(NULL, NULL, TRUE)) {
            foreach ($form_data as $key => $value) {
                // Sanitize data received via form fields:
                $form_data[$key] = Apilogin::xssafeLogin($value, 'UTF-8', $key);
            }
            $required_keys = array('username_field', 'password_field', 'secureConnect', 'redirect_target');
            $attributes = GetFormAttributes($i18n, $form_data, $required_keys, $ignore_attributes);
            $form_data = $attributes;
        }
        else {
            // Not a POST request. Redirect to /login instead:
            error_log("FAILED API GET ACCESS: IP address: " . $userip);
            delete_cookie("sessionId");
            header('Location: /login');
            exit;
        }

        // Get 'System' object
        $System = $CI->cceClient->getObject('System');
        $API = $CI->cceClient->get($System['OID'], 'API');

        // Is API access allowed?
        $api_access = '0';
        if (isset($API['enabled'])) {
            if ($API['enabled'] == '1') {
                $api_access = '1';
            }
        }
        if ($api_access == '0') {
            // Not a POST request. Redirect to /login instead:
            error_log("ACCESS AGAINST DISABLED API FROM: IP address: " . $userip);
            delete_cookie("sessionId");
            $form_data = array();
            header('Location: /login');
            exit;
        }

        if (!$this->apiAccessAllowsIp($API, isset($_SERVER['REMOTE_ADDR']) ? $_SERVER['REMOTE_ADDR'] : '')) {
            error_log("APILOGIN DENIED BY api_access FROM: " . (isset($_SERVER['REMOTE_ADDR']) ? $_SERVER['REMOTE_ADDR'] : ''));
            delete_cookie("sessionId");
            Log403Error("/gui/Forbidden403");
        }

        if ((!isset($form_data['username_field'])) || (!isset($form_data['password_field']))) {
            // No login data posted. Redirect to /login instead:
            error_log("FAILED API POST ACCESS: " . json_encode($form_data) . " - IP address: " . $userip);
            delete_cookie("sessionId");
            header('Location: /login');
            exit;
        }

        //
        //-- Form data has been sanitized and validated. Now we check if it matches:
        //

        // Rate limiting check first:
        $invalid_login_check_result = $CI->check_invalid_login();
        if (!empty($invalid_login_check_result['ERROR'])) {
            $CI->add_invalid_login();
            bx_error_log("Apilogin.php: Invalid login attempt. Max attempts reached, redirecting to /login_denied!");
            return redirect()->to(base_url('login_denied'));
        }

        if ((isset($form_data['username_field'])) && (isset($form_data['password_field']))) {
            bx_error_log("Login.php: We have a Username and Password.");
            if (($form_data['username_field'] != '') && ($form_data['password_field'] != '')) {
                $sessionId = $CI->cceClient->auth($form_data['username_field'], $form_data['password_field']);

                if (($sessionId != '') && ($sessionId != 'expired')) {
                    $CI->enc_pwd($form_data['password_field']);

                    // Get 'User' Object and 'Shell' NameSpace:
                    $loginUser = $CI->cceClient->get($CI->cceClient->whoami());
                    $userShell = $CI->cceClient->get($loginUser['OID'], 'Shell');

                    // Store BX_SESSION and initialize Session-Data:
                    $CI->setBX_SESSION_sessionId($sessionId);
                    $CI->setAUTH_STAGE('PWDAUTH');
                    $CI->setBX_SESSION($form_data['username_field'], $sessionId, $loginUser, $userShell['enabled']);
                    $CI->setUserLogged($sessionId);

                    // Force ServerScriptHelper to use the new credentials:
                    $CI->serverScriptHelper = new ServerScriptHelper($sessionId, $form_data['username_field']);
                    $CI->setSSH($CI->serverScriptHelper);
                    $CI->cceClient = $CI->serverScriptHelper->getCceClient();

                    // Get BX_SESSION again:
                    $BX_SESSION = $CI->getBX_SESSION();

                    // If we have this IP logged as offender, then we remove it:
                    $CI->remove_invalid_login();
                }
                else {
                    // Auth failed — track this attempt:
                    $CI->add_invalid_login();
                    bx_error_log("Apilogin.php: Username and Password are INCORRECT!");
                    return redirect()->to(base_url('/login'));
                }
            }
            else {
                $CI->add_invalid_login();
                bx_error_log("Apilogin.php: Username and Password are INCORRECT!");
                return redirect()->to(base_url('/login'));
            }
        }

        // Get theme preference:
        $BX_SESSION = $CI->getBX_SESSION();
        if (!isset($BX_SESSION['loginUser']['gui_theme'])) {
            $User = $CI->cceClient->getObject('User', array('name' => $BX_SESSION['loginName']));
            $gui_theme = $User['gui_theme'];
        }
        else {
            $gui_theme = $BX_SESSION['loginUser']['gui_theme'];
        }

        // Set theme preference:
        setcookie("gui_theme", $gui_theme, "0", "/");
        $CI->setBX_SESSION_GuiTheme($gui_theme);
        $systemNow = $CI->cceClient->getObject('System', array('cce_nocache' => 'cce_nocache'));
        $twoFA = $this->apilogin2FAAction($systemNow, $BX_SESSION['loginUser']);
        if ($twoFA === 'challenge') {
            bx_error_log("Apilogin.php: password accepted, 2FA still required");
            return redirect()->to(base_url('login') . '?auth_check=2FA');
        }
        if ($twoFA === 'setup') {
            bx_error_log("Apilogin.php: 2FA required but not configured");
            $CI->setTwoFactorSetupRequiredState(true);
            return redirect()->to('/user/personalTwoFactor');
        }
        $CI->setTwoFactorSetupRequiredState(false);
        $CI->setAUTH_STAGE('SUCCESS');
        $CI->setUserLogged($BX_SESSION['sessionId']);
        $BX_SESSION = $CI->getBX_SESSION();

        if (isset($form_data['redirect_target'])) {
            $redirect_target = $form_data['redirect_target'];
        }
        else {
            $redirect_target = '/gui';
        }

        bx_error_log("Login.php: Final redirect to: " . $redirect_target);
        return redirect()->to(base_url() . $redirect_target);
    }

    // Same shape as cced-api isTokenAllowed: empty api_access denies.
    private function apiAccessAllowsIp($API, $ip) {
        if (!is_array($API) || !isset($API['api_access']) || ($API['api_access'] === '')) {
            return false;
        }
        if (is_array($API['api_access'])) {
            $list = $API['api_access'];
        }
        else {
            $list = $this->cceClient->scalar_to_array($API['api_access']);
        }
        if (!is_array($list) || (count($list) === 0)) {
            return false;
        }
        foreach ($list as $cidr) {
            if ($this->ipInCidr($ip, $cidr)) {
                return true;
            }
        }
        return false;
    }

    private function ipInCidr($ip, $cidr) {
        $cidr = trim((string) $cidr);
        $ipBin = @inet_pton($ip);
        if (($ipBin === false) || ($cidr === '')) {
            return false;
        }
        if (strpos($cidr, '/') === false) {
            $other = @inet_pton($cidr);
            return (($other !== false) && ($other === $ipBin));
        }
        $parts = explode('/', $cidr, 2);
        $netBin = @inet_pton($parts[0]);
        if (!isset($parts[1]) || !preg_match('/\A[0-9]{1,3}\z/', $parts[1])) {
            return false;
        }
        $bits = (int) $parts[1];
        if (($netBin === false) || (strlen($netBin) !== strlen($ipBin))) {
            return false;
        }
        $max = strlen($ipBin) * 8;
        if (($bits < 0) || ($bits > $max)) {
            return false;
        }
        $full = intdiv($bits, 8);
        if (($full > 0) && (substr($ipBin, 0, $full) !== substr($netBin, 0, $full))) {
            return false;
        }
        $rem = $bits % 8;
        if ($rem === 0) {
            return true;
        }
        $mask = (0xff << (8 - $rem)) & 0xff;
        return ((ord($ipBin[$full]) & $mask) === (ord($netBin[$full]) & $mask));
    }

    // No getAllowed(): that redirects when auth_stage is not finished.
    // Policy uses the User fields. Challenge only if a secret exists.
    // Otherwise the setup page, same as Login.php around line 910.
    private function apilogin2FAAction($system, $user) {
        if (!is_array($user) || !isset($user['name'])) {
            return '';
        }
        if ($user['name'] === 'admin') {
            return '';
        }
        $policyHit = $this->serverPolicyRequires2FA($system, $user);
        $requires = ($policyHit || $this->siteRequires2FA($user));
        $has = ($this->hasModern2FA($user['name']) || $this->hasLegacy2FA($user['name']));
        if ($requires && $has) {
            return 'challenge';
        }
        if ($requires && !$has) {
            return 'setup';
        }
        return '';
    }

    private function serverPolicyRequires2FA($system, $user) {
        if (!is_array($system) || !isset($system['gui_2fa']) || ($system['gui_2fa'] !== '1')) {
            return false;
        }
        $policy = isset($system['gui_2fa_users']) ? $system['gui_2fa_users'] : 'ALL';
        if ($policy === 'ALL') {
            return true;
        }
        $capLevels = array();
        if (isset($user['capLevels']) && ($user['capLevels'] !== '')) {
            $capLevels = array_filter(explode('&', $user['capLevels']));
        }
        $isAdmin = (($user['name'] === 'admin')
            || (!empty($user['systemAdministrator']) && ($user['systemAdministrator'] != '0')));
        if ($policy === 'ADMINS') {
            return $isAdmin;
        }
        if ($policy === 'PRIVILEGED') {
            return ($isAdmin || in_array('siteAdmin', $capLevels));
        }
        return false;
    }

    private function siteRequires2FA($user) {
        if (empty($user['site'])) {
            return false;
        }
        $siteShell = $this->cceClient->getObject('Vsite', array('name' => $user['site']), 'Shell');
        return ($siteShell && isset($siteShell['GoogleAuthentication']) && ($siteShell['GoogleAuthentication'] === '1'));
    }

    private function hasModern2FA($username) {
        $user = $this->cceClient->getObject('User', array('name' => $username));
        if (!$user || !isset($user['OID'])) {
            return false;
        }
        $tfa = $this->cceClient->get($user['OID'], 'TwoFactorAuth');
        if (!$tfa || !isset($tfa['enabled']) || ($tfa['enabled'] != '1')) {
            return false;
        }
        if (!isset($tfa['secret_encrypted']) || ($tfa['secret_encrypted'] === '')) {
            return false;
        }
        return true;
    }

    private function hasLegacy2FA($username) {
        $CI =& get_instance();
        $output = '';
        $ret = $CI->serverScriptHelper->shell("/usr/sausalito/sbin/gauth_check.sh " . escapeshellarg($username), $output, 'root', $CI->getBX_SESSION()['sessionId']);
        return ($ret === 0);
    }
}

/*
Copyright (c) 2008-2025 Michael Stauber, SOLARSPEED.NET
Copyright (c) 2008-2025 Team BlueOnyx, BLUEONYX.IT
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