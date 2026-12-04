<?php

// INDEX Files need to be defined as per the Control Panel
$globals['index'] = 'index.php?';
$globals['admin_index'] = 'index.php?';

$globals['softpanel'] = 'olspanel';

class softpanel{

	var $loaded = 0;
	var $unique;
	var $rawdata = array();
	var $user;
	var $spaceremain;
	var $domainroots;
	var $mysql = array();
	var $theme = array();
	var $env;
	
    function __construct() {
        $username = $_SERVER['PANEL_USERNAME'] ?? '';
        $binding = getenv('UBERPANEL_OLSAPP_BINDING');
        $sessions = getenv('UBERPANEL_OLSAPP_SESSIONS');
        if (!$binding || !$sessions || !$username || $username === 'root') {
            http_response_code(403); exit('A hosting account is required.');
        }
        if (isset($_GET['ols_session'])) {
            http_response_code(403); exit('Legacy credential handoffs are disabled. Reopen the installer from the panel.');
        }
        session_name('UBERPANEL_OLSAPP');
        session_save_path($sessions);
        ini_set('session.use_strict_mode', '1');
        session_set_cookie_params(['lifetime'=>0, 'path'=>'/3rdparty/olsapp/',
            'secure'=>true, 'httponly'=>true, 'samesite'=>'Strict']);
        session_start();
        // Remove the former plaintext API/identity browser cookies.
        foreach (['api', 'username', 'userid', 'full_name', 'email'] as $name) {
            if (isset($_COOKIE[$name])) setcookie($name, '', ['expires'=>1, 'path'=>'/',
                'secure'=>true, 'httponly'=>true, 'samesite'=>'Strict']);
        }
        if (isset($_GET['sso_token'])) {
            require_once dirname(__DIR__, 2) . '/sso_client.php';
            $identity = uberpanel_redeem_sso($_GET['sso_token'], 'olsapp');
            if (!$identity || $identity['username'] !== $username ||
                !hash_equals($binding, $identity['password'])) {
                http_response_code(403); exit('Invalid or expired installer handoff.');
            }
            session_regenerate_id(true);
            $_SESSION = ['username'=>$username, 'binding'=>$binding, 'expires'=>time()+3600,
                         'csrf'=>bin2hex(random_bytes(32))];
            $query = $_GET; unset($query['sso_token']);
            header('Cache-Control: no-store'); header('Referrer-Policy: no-referrer');
            header('Location: /3rdparty/olsapp/index.php' . ($query ? '?'.http_build_query($query) : ''));
            exit;
        }
        if (($_SESSION['username'] ?? '') !== $username ||
            !hash_equals($binding, $_SESSION['binding'] ?? '') ||
            ($_SESSION['expires'] ?? 0) <= time()) {
            $_SESSION = []; session_destroy();
            http_response_code(403); exit('Reopen the application installer from the panel.');
        }
        $mutation = in_array($_GET['view'] ?? '', ['backup_bg','restore_bg','clone_bg','staging_bg','live_bg','download'], true);
        if (($_SERVER['REQUEST_METHOD'] === 'POST' || $mutation) &&
            !hash_equals($_SESSION['csrf'], $_SERVER['HTTP_X_OLSAPP_CSRF'] ?? $_POST['olsapp_csrf'] ?? $_GET['olsapp_csrf'] ?? '')) {
            http_response_code(403); exit('Invalid installer request token. Reload the page.');
        }
        session_write_close(); // Background actions must not block other requests.
        $this->username = $username;
        $results = $this->auth_me('', ['v'=>1]);
        if (empty($results['user_id'])) {
            http_response_code(403); exit('Installer account authorization failed.');
        }
        $this->userid = $results['user_id'];
        $this->full_name = $results['full_name'];
        $this->email = $results['email'];
        $this->theme = ['softimages'=>'softimages', 'url'=>'themes', 'admin_url'=>'enduser/themes',
                        'logout'=>'/logout/', 'panel_url'=>'/'];
        $this->env = '';
        $this->loaded = 1;
    }

    private function auth_me($type, $parms) {
        $port = trim(file_get_contents('/etc/olspanel/port'));
        if (!ctype_digit($port)) return [];
        $curl = curl_init('https://127.0.0.1:'.$port.'/api/'.$type);
        curl_setopt_array($curl, [CURLOPT_POST=>true,
            CURLOPT_POSTFIELDS=>http_build_query($parms), CURLOPT_RETURNTRANSFER=>true,
            CURLOPT_CONNECTTIMEOUT=>3, CURLOPT_TIMEOUT=>30, CURLOPT_FOLLOWLOCATION=>false,
            CURLOPT_PROTOCOLS=>CURLPROTO_HTTPS, CURLOPT_PROXY=>'',
            CURLOPT_CAINFO=>'/etc/olspanel/cert.pem', CURLOPT_SSL_VERIFYPEER=>true,
            CURLOPT_SSL_VERIFYHOST=>0,
            CURLOPT_HTTPHEADER=>['X-Uberpanel-Olsapp: '.getenv('UBERPANEL_OLSAPP_API')]]);
        $body = curl_exec($curl); $status = curl_getinfo($curl, CURLINFO_HTTP_CODE); curl_close($curl);
        $data = $status === 200 && is_string($body) ? json_decode($body, true) : null;
        return is_array($data) ? $data : [];
    }

	// A unique string to identify the server
	function unique(){
		return '';
	}
	
	// If any raw data is required to be loaded first for the user info
	function rawdata(){
		//return $_CPANEL;
	}
	
	function userdata(){
		global $loaded_scripts, $globals;
	 $parms = ['v' => 1];
    $results = $this->auth_me("", $parms); // Assuming 'home' returns user limits
    
		$user = array();
		$user['name'] = $this->username; // Username of the account used for MySQL purposes
		$user['displayname'] = $this->username;// For displaying the actual name
		$user['email'] = $this->email; // Email of the account
		$user['domain'] = $results['main_domain']; // Primary Domain of the account
		$user['homedir'] = '/home/'.$this->username.'';// Home Dir of the account
		
		
		$user['softdir'] = '/home/'.$this->username.'';
		
		//To check whether the user belongs to any ACL plan and load iscripts according to plan (Version 3.4)
		if(file_exists($globals['path'].'/conf/plans.acl')){
			$get_user_plan = unserialize(implode('', file($globals['path'].'/conf/plans.acl')));
			if(!empty($get_user_plan['users'][$user['name']])){
				$temp = unserialize(implode('', file($globals['path'].'/conf/'.$get_user_plan['users'][$user['name']].'.plan')));
				$loaded_scripts = $temp['scripts'];
			}
		}
		
		return $user;
		
	}
	
	
function websitePHP($domain) {
    foreach ($this->auth_me('domain_list/', ['v'=>1]) as $item) {
        if (in_array(strtolower($domain), [strtolower($item['domain'] ?? ''), 'www.'.strtolower($item['domain'] ?? '')], true)) return $item['php'] ?? '';
    }
    return '';
}

function domainroots(){
    $parms = ['v' => 1];
    $results = $this->auth_me("domain_list/", $parms);

    $array = array();

    // Check if API returned a valid list
    if (!empty($results) && is_array($results)) {
        foreach ($results as $item) {
            if (isset($item['domain']) && isset($item['path'])) {
                $array[$item['domain']] = $item['path']; // Use domain as key and path as value
            }
        }
    }

    return $array;
}
	


	//The Host of the Database
	function dbhost($type = 'mysql'){
		return 'localhost'; // If any other host please return that!	
	}
	
	//The Maximum Number of Database
	function maxdb($type = 'mysql') {
    $parms = ['v' => 1];
    $results = $this->auth_me("", $parms); // Assuming 'home' returns user limits
    
    // Ensure db_limit exists and is a valid integer-like value
    if (isset($results['db_limit']) && is_numeric($results['db_limit'])) {
        return (int)$results['db_limit'];
    } else {
        // Default value if not found or not valid
        return 100000;
    }
}


	
	//List the databases of this user
	function listdbs($type = 'mysql') {
    $parms = ['v' => 1];
    $results = $this->auth_me("database_list/", $parms); 

    $array = array();

    // Make sure the response contains 'databases' and is an array
    if (!empty($results['databases']) && is_array($results['databases'])) {
        foreach ($results['databases'] as $dbname) {
            $array[$dbname] = $dbname; // Add each db name as key and value
        }
    }

    return $array;
}

	
	//List the MySQL database users
	function listdbusers($type = 'mysql') {
    // Make the authenticated API request to get the list of DB users
    $parms = ['v' => 1];
    $results = $this->auth_me("database_userlist/", $parms);

    $array = array();

    if (!empty($results['users']) && is_array($results['users'])) {
        foreach ($results['users'] as $user) {
            $array[$user] = $user; // Use the username as both key and value
        }
    }

    return $array;
}


	
	function dbsused() {
    $parms = ['v' => 1];
    $results = $this->auth_me("", $parms);
    return (int)$results['db_used'];
}

	
	// Return the DBNAME as per the panel
	// e.g if dbname is given and a prefix is required then please give it here
	function dbname($dbname) {
        $prefix = $this->username.'_'; 
    return $prefix . $dbname;
}
	
	// Return the DBUSERNAME as per the panel
	// e.g if dbusername is given and a prefix is required then please give it here
	function dbuser($dbuser){
		 $prefix = $this->username.'_'; 
    return $prefix . $dbuser;
	}
	
	function dbexists($dbname){
    $parms = ['dbname' => $dbname];
    $response = $this->auth_me("database_exists/", $parms);
    
    // Expecting: {"exists": true/false}
    return !empty($response['exists']) && $response['exists'] === true;
}

function dbuserexists($dbuser){
    $parms = ['dbuser' => $dbuser];
    $response = $this->auth_me("check_db_user/", $parms);
    
    // Expecting: {"exists": true/false}
    return !empty($response['exists']) && $response['exists'] === true;
}


function set_permission($full_path){
    // PHP already runs as the hosting account; no privileged recursive chown.
    return true;
}

	//This will create a Database
function createdb($dbname, $dbuser, $dbpass, $type = 'mysql') {
    // Get the username prefix (optional, remove if not needed)
    $prefix = $this->username . '_';

    // Check if the dbname already contains the prefix and remove it if present
    if (strpos($dbname, $prefix) === 0) {
        $dbname = substr($dbname, strlen($prefix)); // Remove the prefix from the beginning
    }

    // Check if the dbuser already contains the prefix and remove it if present
    if (strpos($dbuser, $prefix) === 0) {
        $dbuser = substr($dbuser, strlen($prefix)); // Remove the prefix from the beginning
    }

    // Prepare the parameters to send to the API
    $parms = [
        'dbname'   => $dbname,
        'dbuser'   => $dbuser,
        'dbpass'   => $dbpass,
        'dbpassc'  => $dbpass
    ];

    // Call the API using your existing auth_me method
    $response = $this->auth_me('db_make/', $parms);

    // Check the API response
    if (!empty($response['success']) && $response['success'] === true) {
        return true;
    }

    return false;
}


	
	//Delete a Database and user
	function deldb($dbname, $dbuser, $type = 'mysql') {
		// $dbuser might not be auto-deleted because it may be connected to multiple databases

    $params = [
        'v' => 1,
        'action' => 'delete'
    ];

    $results = $this->auth_me("db_edit/" . urlencode($dbname) . "/", $params);

    // Optionally check the response:
    if (isset($results['success'])) {
        return true;
    } else {
        // You can log or return error message if needed
        // error_log($results['error']);
        return false;
    }
}


function spaceremain(){
    // Call the authenticated API to get disk info
    $parms = ['v' => 1];
    $results = $this->auth_me("", $parms);

   $disk_limit = $results['disk_limit'] ?? '∞';
    $disk_used  = $results['disk_used'] ?? '0 KB';

    // If disk_limit is ∞, treat it as unlimited
    if ($disk_limit === '∞') {
        $disk_limit = "100000 MB";  // Treat it as a large value if it's unlimited
    }else{
		$disk_limit = "$disk_limit MB";
	}

    // Convert human-readable size to bytes
	
  $limit_bytes = $this->convertToBytes($disk_limit);
  $used_bytes  = $this->convertToBytes($disk_used);

    // Calculate remaining space in bytes
    $remaining_bytes = $limit_bytes - $used_bytes;

    // Return the remaining space in bytes
    return $remaining_bytes;
}

private function convertToBytes($val) {
    
    $parts = explode(" ", $val);
    if (count($parts) != 2) {
      
        return 0;
    }

    $size = $parts[0];
    $unit = strtoupper($parts[1]);
    
     
    $num = floatval($size); // Convert the value to a number
    
    // Handle different units (KB, MB, GB) by converting everything to bytes
    switch ($unit) {
        case 'GB':  // GB
        
            return $num * 1024 * 1024 * 1024;  // Convert GB to bytes
        case 'MB':  // MB
           
            return $num * 1024 * 1024;         // Convert MB to bytes
        case 'KB':  // KB
           
            return $num * 1024;                // Convert KB to bytes
        default:    // Assume bytes if no unit is provided
          
            return $num; // Return as bytes if the value is already in bytes
    }
}






 


	
	// Add a CRON JOB
function addcron($min, $hour, $day, $month, $weekday, $command, $mail = '') {	
    $params = [
        'minute'  => $min,
        'hour'    => $hour,
        'day'     => $day,
        'month'   => $month,
        'weekday' => $weekday,
        'comm'    => $command
    ];

    $response = $this->auth_me("cronjob_add/", $params);

    if (isset($response['success']) && $response['success'] === true) {
        return true;
    } else {
        // Optionally log or return error
        return false;
    }
}

	
	function delcron($command) {
    // Step 1: Get line number from value
    $findParams = [
        'value' => $command
    ];
   $findResponse = $this->auth_me("cronjob_list/", $findParams);
 
    // Check if the line number was found
    if (!isset($findResponse['line_number'])) {
        // You can log or return an error
        // error_log("Cron job not found for command: " . $command);
        return false;
    }

    $lineNumber = $findResponse['line_number'];

    // Step 2: Call delete API
    $deleteParams = [
        'action' => 'delete'
    ];
    $deleteResponse = $this->auth_me("cronjob_delete/" . $lineNumber . "/", $deleteParams);

    // Check for success
    if (isset($deleteResponse['success'])) {
        return true;
    }

    // Optionally handle error
    // error_log($deleteResponse['error']);
    return false;
}

	
	
	// Lists the users details
	// $starting is for usernames starting with these characters
	// $limit if specified should return only that number of rows
    function listusers($starting = '', $limit = 0) {
        return [$this->username => ['softdir'=>'/home/'.$this->username, 'email'=>$this->email]];
    }
}
