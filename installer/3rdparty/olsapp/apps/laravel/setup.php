<?php
// Uberpanel: per-install APP_KEY (upstream shipped a fixed one) and production defaults.
$uber_app_key = base64_encode(random_bytes(32));

return array(
    "database_info" => [],
    "database" => array(),

   "create_file" => array(
    array(
        "file_name" => ".htaccess",
        "type" => "create",
        "location" => "root",
        "content" => <<<HTACCESS
        # Prevent access to dotfiles like .env
<FilesMatch "^\.">
    <IfModule !mod_authz_core.c>
        Order deny,allow
        Deny from all
    </IfModule>
    <IfModule mod_authz_core.c>
        Require all denied
    </IfModule>
</FilesMatch>

RewriteEngine On
RewriteRule ^{{rewriteBase}}/?$ {{siteURL}} [R=301,L]
HTACCESS
    ),
    array(
        "file_name" => "olsapp.txt",
        "type" => "create",
        "location" => "root",
        "content" => <<<TEXT
Installed by UberPanel
TEXT
    ),
array(
    "file_name" => "index.php", 
    "type" => "create",
    "location" => "root",
    "content" => <<<PHP
<?php
header("Location: public/");
exit;
PHP
)
,
array(
        "file_name" => ".env",
        "type" => "create",
        "location" => "root",
        "content" => <<<TEXT
APP_NAME=Laravel
APP_ENV=production
APP_KEY=base64:{$uber_app_key}
APP_DEBUG=false
APP_TIMEZONE=UTC
APP_URL={{siteURL}}

APP_LOCALE=en
APP_FALLBACK_LOCALE=en
APP_FAKER_LOCALE=en_US

APP_MAINTENANCE_DRIVER=file
# APP_MAINTENANCE_STORE=database

PHP_CLI_SERVER_WORKERS=4

BCRYPT_ROUNDS=12

LOG_CHANNEL=stack
LOG_STACK=single
LOG_DEPRECATIONS_CHANNEL=null
LOG_LEVEL=debug

DB_CONNECTION=mysql
DB_HOST={{dbHost}}
DB_PORT=3306
DB_DATABASE={{dbName}}
DB_USERNAME={{dbUser}}
DB_PASSWORD={{dbPass}}

SESSION_DRIVER=file
SESSION_LIFETIME=120
SESSION_ENCRYPT=false
SESSION_PATH=/
SESSION_DOMAIN=null

BROADCAST_CONNECTION=log
FILESYSTEM_DISK=local
QUEUE_CONNECTION=sync

CACHE_STORE=file
CACHE_PREFIX=

MEMCACHED_HOST=127.0.0.1

REDIS_CLIENT=phpredis
REDIS_HOST=127.0.0.1
REDIS_PASSWORD=null
REDIS_PORT=6379

MAIL_MAILER=log
MAIL_SCHEME=null
MAIL_HOST=127.0.0.1
MAIL_PORT=2525
MAIL_USERNAME=null
MAIL_PASSWORD=null
MAIL_FROM_ADDRESS="hello@example.com"
MAIL_FROM_NAME="\${APP_NAME}"

AWS_ACCESS_KEY_ID=
AWS_SECRET_ACCESS_KEY=
AWS_DEFAULT_REGION=us-east-1
AWS_BUCKET=
AWS_USE_PATH_STYLE_ENDPOINT=false

VITE_APP_NAME="\${APP_NAME}"
TEXT
    )    
),

    "change_file" => array(
        array(
            "file_name" => ".env",
            "sample_file_name" => "",
            "location" => "root",
            "replace_map" => array()
        ),
        // Add more file rules here if needed
    ),
    
 "move" => [["move" => 1, "source_path" => "laravel-945f4e5a9fd3695dc0ee512f497c650fb82cfbb8"]],
    
 "download" => json_decode(file_get_contents(__DIR__ . '/../sources.json'), true)['laravel'] + ['target_name' => 'package.zip', 'ext' => 'zip', 'type' => 'remote']      
    
);
