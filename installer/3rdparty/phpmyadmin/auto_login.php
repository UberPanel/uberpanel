<?php
require_once dirname(__DIR__) . '/sso_client.php';
header('Cache-Control: no-store');
header('Referrer-Policy: no-referrer');
session_name('SignonSession');
session_set_cookie_params(['path' => '/', 'secure' => true, 'httponly' => true, 'samesite' => 'Lax']);
session_start();
if (isset($_GET['logout'])) {
    $_SESSION = [];
    session_destroy();
    setcookie('SignonSession', '', ['expires' => time() - 86400, 'path' => '/', 'secure' => true, 'httponly' => true, 'samesite' => 'Lax']);
    header('Location: /');
    exit;
}
$credentials = uberpanel_redeem_sso($_GET['sso_token'] ?? '', 'phpmyadmin');
if ($credentials === null) {
    http_response_code(403);
    exit('Invalid or expired sign-on ticket. Open phpMyAdmin from UberPanel again.');
}
session_regenerate_id(true);
$_SESSION['PMA_single_signon_user'] = $credentials['username'];
$_SESSION['PMA_single_signon_password'] = $credentials['password'];
$_SESSION['PMA_single_signon_host'] = 'localhost';
session_write_close();
header('Location: index.php?server=1');
exit;
