<?php
/** UberPanel ticket login. The plugin identifier stays compatible with existing configs. */
class olspanellogin extends rcube_plugin
{
    public $task = 'login';
    private $credentials = null;

    function init()
    {
        $ticket = $_GET['sso_token'] ?? '';
        if ($ticket === '') {
            return;
        }
        header('Cache-Control: no-store');
        header('Referrer-Policy: no-referrer');
        require_once dirname(__DIR__, 3) . '/sso_client.php';
        $this->credentials = uberpanel_redeem_sso($ticket, 'roundcube');
        if ($this->credentials === null) {
            http_response_code(403);
            exit('Invalid or expired sign-on ticket. Open webmail from UberPanel again.');
        }
        $rcmail = rcmail::get_instance();
        $rcmail->logout_actions();
        $rcmail->kill_session();
        $this->add_hook('startup', [$this, 'startup']);
        $this->add_hook('authenticate', [$this, 'authenticate']);
    }

    function startup($args)
    {
        $args['action'] = 'login';
        return $args;
    }

    function authenticate($args)
    {
        $args['user'] = $this->credentials['username'];
        $args['pass'] = $this->credentials['password'];
        $args['host'] = 'localhost';
        $args['cookiecheck'] = false;
        $args['valid'] = true;
        return $args;
    }
}
