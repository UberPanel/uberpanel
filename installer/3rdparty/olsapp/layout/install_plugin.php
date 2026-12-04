<?php
http_response_code(410);
header('Content-Type: application/json');
echo json_encode(['success' => false, 'message' => 'Optional WordPress plugin installation is disabled until pinned official sources and SHA256 checksums are available.']);
exit;
