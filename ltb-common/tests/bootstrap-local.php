<?php
// Run this branch's sources ahead of an installed ltb-common (vendor linked from an application):
//   vendor/bin/phpunit --bootstrap tests/bootstrap-local.php
$loader = require __DIR__ . '/../vendor/autoload.php';
$loader->addPsr4('Ltb\\', __DIR__ . '/../src/Ltb', true);
