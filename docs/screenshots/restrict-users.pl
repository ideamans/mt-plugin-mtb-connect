# 撮影用: 「連携できるユーザー」を絞った状態にする（hanako と、架空の taro / 佐藤 太郎）。
# 引数 off で既定（すべてのユーザー）に戻す。taro はサインインできないよう無効のまま作る
use strict; use MT;
my $mt = MT->new or die MT->errstr;
my $p = MT->component('MtbConnect');
if ( ( $ARGV[0] || '' ) eq 'off' ) {
    $p->set_config_value( $_->[0], $_->[1], 'system' ) for [ all_users => 1 ], [ allowed_users => '' ], [ allowed_user_ids => [] ];
    exit;
}
my $t = MT->model('author')->load( { name => 'taro' } ) || MT->model('author')->new;
$t->name('taro'); $t->nickname('佐藤 太郎'); $t->email('taro@example.com');
$t->type(1); $t->status(2); $t->auth_type('MT'); $t->set_password( join '', map { chr( 97 + int rand 26 ) } 1 .. 32 );
$t->save or die $t->errstr;
my @names = qw(hanako taro);
my @ids = map { MT->model('author')->load( { name => $_, type => 1 } )->id } @names;
$p->set_config_value( all_users        => 0,                 'system' );
$p->set_config_value( allowed_users    => join( "\n", @names ), 'system' );
$p->set_config_value( allowed_user_ids => \@ids,             'system' );
