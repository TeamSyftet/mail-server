<?php
// PostfixAdmin custom settings aligned with Dovecot & Postfix
$CONF['encrypt'] = 'php_crypt:SHA512';
$CONF['domain_path'] = 'YES';
$CONF['domain_in_mailbox'] = 'NO';
$CONF['quota'] = 'YES';
$CONF['quota_multiplier'] = '1048576';
$CONF['fetchmail'] = 'NO';
$CONF['show_footer_text'] = 'NO';

// Allow POSTFIXADMIN_SETUP_PASSWORD in .env to be a plain-text password
// (deterministically hashed to SHA512-CRYPT so setup.php accepts it directly)
$rawSetupPw = getenv('POSTFIXADMIN_SETUP_PASSWORD');
if ($rawSetupPw && $rawSetupPw !== 'changeme' && strpos($rawSetupPw, '$') !== 0) {
    $salt = substr(hash('sha256', 'pfa-setup:' . $rawSetupPw), 0, 16);
    $CONF['setup_password'] = crypt($rawSetupPw, '$6$' . $salt . '$');
}
