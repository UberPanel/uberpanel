<?php
// Uberpanel: per-install secrets (upstream shipped fixed keys shared by every shop).
$ps_gen = (function () {
    $rand = static fn(int $n): string => substr(str_replace(['+', '/', '='], '', base64_encode(random_bytes($n * 2))), 0, $n);
    $hdr = hex2bin('def00000');
    $key = random_bytes(32);
    $rsa = openssl_pkey_new(['private_key_bits' => 2048, 'private_key_type' => OPENSSL_KEYTYPE_RSA]);
    openssl_pkey_export($rsa, $priv);
    return [
        'secret' => $rand(64),
        'cookie_key' => strtolower($rand(64)),
        'cookie_iv' => strtolower($rand(32)),
        'new_cookie_key' => bin2hex($hdr . $key . hash('sha256', $hdr . $key, true)),
        'pub' => openssl_pkey_get_details($rsa)['key'],
        'priv' => $priv,
        'date' => date('Y-m-d'),
    ];
})();
return array(
    "database_info" => array(
        
            "db_file" => "/prestashop/database.sql",
            "default_prefix" => "prestashopza_",
            "default_prefix_change_able" =>1
            
       
    ), 
    
     "database_replace" => array(
        
          
           "[[timestamp]]" => "{{timestamp}}",
          "[[time_now]]" => "{{time_now}}",
          "[[date_now]]" => "{{date_now}}",
            
       
    ),  
    "database" => array(
        
      

        array(
            "table" => "{{tablePrefix}}employee",
            "column" => "firstname",
            "where" => "id_employee=1",
            "value" => "{{adminUser}}",
            "type" => "plain"
        ),
        array(
            "table" => "{{tablePrefix}}employee",
            "column" => "lastname",
            "where" => "id_employee=1",
            "value" => "{{adminUser}}",
            "type" => "plain"
        ),
        array(
            "table" => "{{tablePrefix}}employee",
            "column" => "passwd",
            "where" => "id_employee=1",
            "value" => "{{adminPass}}",
            "type" => "BCRYPT"
        ),
        array(
            "table" => "{{tablePrefix}}employee",
            "column" => "email",
            "where" => "id_employee=1",
            "value" => "{{adminEmail}}",
            "type" => "plain"
        )
        ,
      array(
    "table" => "{{tablePrefix}}configuration",
    "column" => "value",
    "where" => "name='PS_SHOP_NAME'",
    "value" => "{{siteTitle}}",
    "type" => "plain"
),
array(
    "table" => "{{tablePrefix}}shop_url",
    "column" => "domain",
    "where" => "id_shop_url=1",
    "value" => "{{siteDomain}}",
    "type" => "plain"
),
array(
    "table" => "{{tablePrefix}}shop_url",
    "column" => "domain_ssl",
    "where" => "id_shop_url=1",
    "value" => "{{siteDomain}}",
    "type" => "plain"
),
array(
    "table" => "{{tablePrefix}}shop_url",
    "column" => "physical_uri",
    "where" => "id_shop_url=1",
    "value" => "{{rewriteBase}}/",
    "type" => "plain"
),
array(
    "table" => "{{tablePrefix}}configuration",
    "column" => "value",
    "where" => "name='PS_SHOP_DOMAIN'",
    "value" => "{{siteDomain}}",
    "type" => "plain"
),
array(
    "table" => "{{tablePrefix}}configuration",
    "column" => "value",
    "where" => "name='PS_SHOP_DOMAIN_SSL'",
    "value" => "{{siteDomain}}",
    "type" => "plain"
),
array(
    "table" => "{{tablePrefix}}configuration",
    "column" => "value",
    "where" => "name='PS_LOGS_EMAIL_RECEIVERS'",
    "value" => "{{adminEmail}}",
    "type" => "plain"
),
array(
    "table" => "{{tablePrefix}}configuration",
    "column" => "value",
    "where" => "name='MA_MERCHANT_MAILS'",
    "value" => "{{adminEmail}}",
    "type" => "plain"
),
array(
    "table" => "{{tablePrefix}}configuration",
    "column" => "value",
    "where" => "name='PS_SHOP_EMAIL'",
    "value" => "{{adminEmail}}",
    "type" => "plain"
)

    ),

   "create_file" => array(
  
  array(
    "file_name" => "app/config/parameters.php",
    "type" => "create",
    "location" => "root",
    "content" => <<<PHP
<?php return array (
  'parameters' => 
  array (
    'database_host' => '{{dbHost}}',
    'database_port' => '',
    'database_name' => '{{dbName}}',
    'database_user' => '{{dbUser}}',
    'database_password' => '{{dbPass}}',
    'database_prefix' => '{{tablePrefix}}',
    'database_engine' => 'InnoDB',
    'mailer_transport' => 'smtp',
    'mailer_host' => '127.0.0.1',
    'mailer_user' => NULL,
    'mailer_password' => NULL,
    'secret' => '{$ps_gen['secret']}',
    'ps_caching' => 'CacheMemcache',
    'ps_cache_enable' => false,
    'ps_creation_date' => '{$ps_gen['date']}',
    'locale' => 'en-US',
    'use_debug_toolbar' => true,
    'cookie_key' => '{$ps_gen['cookie_key']}',
    'cookie_iv' => '{$ps_gen['cookie_iv']}',
    'new_cookie_key' => '{$ps_gen['new_cookie_key']}',
    'api_public_key' => '{$ps_gen['pub']}',
    'api_private_key' => '{$ps_gen['priv']}',
  ),
);
PHP
),

    array(
        "file_name" => ".htaccess",
        "type" => "create",
        "location" => "root",
        "content" => <<<HTACCESS
<IfModule mod_rewrite.c>
<IfModule mod_env.c>
SetEnv HTTP_MOD_REWRITE On
</IfModule>

RewriteEngine on


#Domain: {{siteDomain}}
RewriteRule . - [E=REWRITEBASE:{{rewriteBase}}/]
RewriteRule ^api(?:/(.*))?$ %{ENV:REWRITEBASE}webservice/dispatcher.php?url=$1 [QSA,L]
RewriteRule ^upload/.+$ %{ENV:REWRITEBASE}index.php [QSA,L]

# Images
RewriteCond %{HTTP_HOST} ^{{siteDomain}}$
RewriteRule ^(([\d])(?:\-[\w-]*)?)/.+(\.(?:jpe?g|webp|png|avif))$ %{ENV:REWRITEBASE}img/p/$2/$1$3 [L]
RewriteCond %{HTTP_HOST} ^{{siteDomain}}$
RewriteRule ^(([\d])([\d])(?:\-[\w-]*)?)/.+(\.(?:jpe?g|webp|png|avif))$ %{ENV:REWRITEBASE}img/p/$2/$3/$1$4 [L]
RewriteCond %{HTTP_HOST} ^{{siteDomain}}$
RewriteRule ^(([\d])([\d])([\d])(?:\-[\w-]*)?)/.+(\.(?:jpe?g|webp|png|avif))$ %{ENV:REWRITEBASE}img/p/$2/$3/$4/$1$5 [L]
RewriteCond %{HTTP_HOST} ^{{siteDomain}}$
RewriteRule ^(([\d])([\d])([\d])([\d])(?:\-[\w-]*)?)/.+(\.(?:jpe?g|webp|png|avif))$ %{ENV:REWRITEBASE}img/p/$2/$3/$4/$5/$1$6 [L]
RewriteCond %{HTTP_HOST} ^{{siteDomain}}$
RewriteRule ^(([\d])([\d])([\d])([\d])([\d])(?:\-[\w-]*)?)/.+(\.(?:jpe?g|webp|png|avif))$ %{ENV:REWRITEBASE}img/p/$2/$3/$4/$5/$6/$1$7 [L]
RewriteCond %{HTTP_HOST} ^{{siteDomain}}$
RewriteRule ^(([\d])([\d])([\d])([\d])([\d])([\d])(?:\-[\w-]*)?)/.+(\.(?:jpe?g|webp|png|avif))$ %{ENV:REWRITEBASE}img/p/$2/$3/$4/$5/$6/$7/$1$8 [L]
RewriteCond %{HTTP_HOST} ^{{siteDomain}}$
RewriteRule ^(([\d])([\d])([\d])([\d])([\d])([\d])([\d])(?:\-[\w-]*)?)/.+(\.(?:jpe?g|webp|png|avif))$ %{ENV:REWRITEBASE}img/p/$2/$3/$4/$5/$6/$7/$8/$1$9 [L]
RewriteCond %{HTTP_HOST} ^{{siteDomain}}$
RewriteRule ^c/([\d]+)(\-[\.*\w-]*)/.+(\.(?:jpe?g|webp|png|avif))$ %{ENV:REWRITEBASE}img/c/$1$2$3 [L]
RewriteCond %{HTTP_HOST} ^{{siteDomain}}$
RewriteRule ^c/([a-zA-Z_-]+)(-[\d]+)?/.+(\.(?:jpe?g|webp|png|avif))$ %{ENV:REWRITEBASE}img/c/$1$2$3 [L]
# AlphaImageLoader for IE and fancybox
RewriteRule ^images_ie/?([^/]+)\.(jpe?g|png|gif)$ %{ENV:REWRITEBASE}js/jquery/plugins/fancybox/images/$1.$2 [L]

# Dispatcher
RewriteCond %{REQUEST_FILENAME} -s [OR]
RewriteCond %{REQUEST_FILENAME} -l [OR]
RewriteCond %{REQUEST_FILENAME} -d
RewriteRule ^.*$ - [NC,L]
RewriteRule ^.*$ %{ENV:REWRITEBASE}index.php [NC,L]
</IfModule>

AddType application/vnd.ms-fontobject .eot
AddType font/ttf .ttf
AddType font/otf .otf
AddType application/font-woff .woff
AddType font/woff2 .woff2
<IfModule mod_headers.c>
	<FilesMatch "\.(ttf|ttc|otf|eot|woff|woff2|svg)$">
		Header set Access-Control-Allow-Origin "*"
	</FilesMatch>
</IfModule>

<Files composer.lock>
    # Apache 2.2
    <IfModule !mod_authz_core.c>
        Order deny,allow
        Deny from all
    </IfModule>

    # Apache 2.4
    <IfModule mod_authz_core.c>
        Require all denied
    </IfModule>
</Files>
#If rewrite mod isn't enabled
ErrorDocument 404 {{rewriteBase}}/index.php?controller=404

HTACCESS
    ),
    array(
        "file_name" => "olsapp.txt",
        "type" => "create",
        "location" => "root",
        "content" => <<<TEXT
app.olspnel.com
TEXT
    )
),

   "change_file" => array(
    array(
        "file_name" => "app/config/parameters.php",
      
        "location" => "root", // Adjust if your $targetFolder is not root of Drupal
        "replace_map" => array(
        )
    )
)

,

    
 "download" => array(
        
            "url" => "prestashop",
            "target_name" => "latest.zip",
            "ext" => "zip",
            "type" => "localhost",
            
       
    )
    ,
 "extract" => array(
        
            "target_name" => "prestashop.zip",
            "ext" => "zip",
          
    )
    ,   
"delete" => array(
    array(
        "path" => "install"
    )
)
    
);
