<?php
/** UberPanel's local, single-use credential exchange. */
function uberpanel_redeem_sso(string $ticket, string $purpose): ?array {
    if (!preg_match('/\A[0-9a-f]{64}\z/D', $ticket)) {
        return null;
    }
    $port = trim(file_get_contents('/etc/olspanel/port'));
    if (!ctype_digit($port)) {
        return null;
    }
    $curl = curl_init('https://127.0.0.1:' . $port . '/internal/sso/redeem/');
    curl_setopt_array($curl, [
        CURLOPT_POST => true,
        CURLOPT_POSTFIELDS => http_build_query(['token' => $ticket, 'purpose' => $purpose]),
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_CONNECTTIMEOUT => 3,
        CURLOPT_TIMEOUT => 10,
        CURLOPT_PROTOCOLS => CURLPROTO_HTTPS,
        CURLOPT_FOLLOWLOCATION => false,
        CURLOPT_PROXY => '',
        // Trust only this installation's certificate. Its hostname may be the
        // public panel name, whereas this connection must stay on loopback.
        CURLOPT_CAINFO => '/etc/olspanel/cert.pem',
        CURLOPT_SSL_VERIFYPEER => true,
        CURLOPT_SSL_VERIFYHOST => 0,
    ]);
    $body = curl_exec($curl);
    $status = curl_getinfo($curl, CURLINFO_HTTP_CODE);
    curl_close($curl);
    if ($status !== 200 || $body === false) {
        return null;
    }
    $data = json_decode($body, true);
    return is_array($data) && isset($data['username'], $data['password']) ? $data : null;
}
