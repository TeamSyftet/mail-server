<?php
// Authenticate outbound SMTP submission using the logged-in IMAP user's credentials
$config['smtp_user'] = '%u';
$config['smtp_pass'] = '%p';

// Internal Docker bridge connections to 'dovecot' and 'postfix' use STARTTLS
// with a certificate issued for MAIL_HOSTNAME, so skip internal peer-name check.
$config['imap_conn_options'] = [
    'ssl' => [
        'verify_peer'       => false,
        'verify_peer_name'  => false,
        'allow_self_signed' => true,
    ],
];

$config['smtp_conn_options'] = [
    'ssl' => [
        'verify_peer'       => false,
        'verify_peer_name'  => false,
        'allow_self_signed' => true,
    ],
];
