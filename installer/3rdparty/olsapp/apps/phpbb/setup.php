<?php
return [
    'database_info'=>[],
    'database'=>[],
    'move'=>[['move'=>1, 'source_path_pattern'=>'phpBB*']],
    'download'=>json_decode(file_get_contents(__DIR__.'/../sources.json'), true)['phpbb'] +
        ['target_name'=>'package.zip', 'ext'=>'zip', 'type'=>'remote'],
    'delete'=>[['path'=>'install']]
];
