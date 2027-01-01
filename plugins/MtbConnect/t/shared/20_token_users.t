# 共有部品 Token・Users。本物の MT::Session と MT::Author（DB）で確かめ、作ったものは消す
use strict; use warnings; use utf8;
use FindBin; use lib "$FindBin::Bin/../../lib";
use Test::More;
binmode Test::More->builder->$_, ":utf8" for qw(output failure_output todo_output);
use MT; MT->new or die MT->errstr;
use Digest::SHA qw(sha256 sha256_hex);
use MIME::Base64 qw(encode_base64url);
use MT::Session;
use MtbConnect::Shared::Token;
use MtbConnect::Shared::Users;

my $K = 'ZT';    # 試験だけの種別
sub issue   { MtbConnect::Shared::Token::issue( $K, 60, 'zt-', 24, @_ ) }
sub consume { MtbConnect::Shared::Token::consume( $K, 60, $_[0], qw(author_id note) ) }
sub find    { MtbConnect::Shared::Token::find( $K, 60, $_[0] ) }
sub count   { MT::Session->count( { kind => $K } ) }
sub age     { my ( $v, $sec ) = @_; my $s = MT::Session->load( { id => sha256_hex($v), kind => $K } ); $s->start( time - $sec ); $s->save or die }

my $v = issue( author_id => 5, note => 'a' );
like $v, qr/\Azt-[A-Za-z0-9_-]{32}\z/, '値の形';
isnt $v, issue(), '毎回違う';
ok !MT::Session->load( { id => $v } ), '値そのものは ID にしない';
ok !( grep { ( $_->data || '' ) =~ /\Q$v\E/ } MT::Session->load( { kind => $K } ) ), '値そのものを保存しない';
is find($v)->get('author_id'), 5, '見つかる'; ok find($v), '見ても消えない';
ok !MtbConnect::Shared::Token::find( 'ZU', 60, $v ), '別の種別では見つからない';
is_deeply consume($v), { author_id => 5, note => 'a' }, '一度だけ使える';
ok !consume($v), '2回目は使えない'; ok !find($v), '使ったものは見つからない';
ok !consume($_), '値でないもの' for undef, '', 'zt-x', [1];

$v = issue(); age( $v, 61 ); ok !find($v), '期限切れは見つからない';
ok !consume($v), '期限切れは使えない'; ok !MT::Session->load( { id => sha256_hex($v) } ), '期限切れでも消す';
$v = issue(); age( $v, 100 ); issue(); ok !MT::Session->load( { id => sha256_hex($v) } ), '発行のときに、残った古いものを掃除する';

# 2つのリクエストが同時に来た場合: 1つめが記録を読んだ直後に、2つめが最後まで終わる
{
    $v = issue( author_id => 7 );
    my ( $orig, $second, $in ) = ( MT::Session->can('load') );
    no warnings 'redefine';
    local *MT::Session::load = sub { my $s = $orig->(@_); if ( !$in++ ) { $second = consume($v) } $s };
    my $first = consume($v);
    is_deeply [ map { $_ ? 1 : 0 } $second, $first ], [ 1, 0 ], '同時に来ても、使えるのは1人だけ';
}
MT::Session->remove( { kind => $K } ); is count(), 0, '片付け';

my $ver = 'a' x 43; my $ch = encode_base64url( sha256($ver) );
*pkce = \&MtbConnect::Shared::Token::pkce_ok;
ok pkce( $ver, $ch ), 'PKCE が合う';
ok !pkce( @$_ ), 'PKCE が合わない' for [ 'b' x 43, $ch ], [ 'a' x 42, encode_base64url( sha256( 'a' x 42 ) ) ], [ $ver, $ver ], [ $ver, '' ], [ $ver, undef ], [ undef, $ch ], [ [$ver], $ch ], [ "$ver\n", $ch ];

# ---- Users ----
my $U = 'MtbConnect::Shared::Users';
my @made;
sub author { my ($n) = @_; my $a = MT->model('author')->new; $a->set_values( { name => $n, nickname => $n, email => '', password => '(none)', type => 1, status => 1, auth_type => 'MT' } ); $a->save or die $a->errstr; push @made, $a; $a }
my $name = "zt-$$-" . time; my ( $a, $b ) = ( author("$name-a"), author("$name-b") );
is $U->can('active')->( $a->id )->id, $a->id, '有効なユーザー';
$a->status(2); $a->save; ok !$U->can('active')->( $a->id ), '無効なユーザーは通さない';
$a->status(1); $a->locked_out_time(time); $a->save; ok !$U->can('active')->( $a->id ), 'ロックされたユーザーは通さない';
$a->locked_out_time(0); $a->save; ok $U->can('active')->( $a->id ), '戻せば通る';
ok !$U->can('active')->($_), 'いないユーザー' for undef, 0, 99999999;

is_deeply [ $U->can('lines')->(" x \r\n\n y\nx\n") ], [ 'x', 'y' ], '1行に1つ';
is_deeply [ $U->can('lines')->( ['x'] ) ], [], '文字列でない値';
my $ok = $U->can('allowed');
ok $ok->( {}, $a ), '何も保存していなければ全員'; ok !$ok->( {}, undef ), 'サインインしていない人は通さない';
my $d = { all_users => '', allowed_users => "$name-a\n$name-none" };
$U->can('clean')->($d);
is_deeply [ @$d{qw(all_users allowed_user_ids)} ], [ 0, [ $a->id ] ], '保存のときに ID に直す（いない名前は入らない）';
ok $ok->( $d, $a ), '一覧にある人'; ok !$ok->( $d, $b ), '一覧に無い人';
$a->name("$name-c"); $a->save; $b->name("$name-a"); $b->save;
ok !$ok->( $d, $b ), '名前を付け替えても通れない'; ok $ok->( $d, $a ), '名前が変わっても本人は通る';
ok !$ok->( { all_users => 0 }, $a ), '一覧が空なら誰も通さない';
like $U->can('field')->( { all_users => 0, allowed_users => '<b>x' }, 'zt', 'L' ), qr/&lt;b&gt;x.*user not found/s, '設定画面: 名前を無害にし、いない人を知らせる';
unlike $U->can('field')->( {}, 'zt', 'L' ), qr/%[sd]/, '設定画面: 書式の記号が残らない';
is $U->can('can_edit')->(), 0, 'サインインした人がいなければ、設定を変えられない';
{
    package FakeApp; sub new { my ( $c, %p ) = @_; bless {%p}, $c } sub mode { $_[0]{mode} } sub param { my ( $s, $n, $v ) = @_; $s->{$n} = $v if @_ > 2; $s->{$n} }
    package main;
    my ( $mine, $other ) = ( bless( {}, 'X' ), bless( {}, 'X' ) );
    local $MT::Plugins{zt} = { object => $mine };
    my $try = sub { my ( $mode, $plugin, $admin ) = @_; no strict 'refs'; no warnings 'redefine'; local *{"${U}::can_edit"} = sub {$admin}; my $q = FakeApp->new( mode => $mode, plugin_sig => 'zt', magic_token => 'M' ); $U->can('guard_reset')->( $q, $plugin ); $q->{magic_token} };
    is $try->( 'reset_plugin_config', $mine, 0 ), '', 'システム管理者でなければ、設定を初期化できない';
    is $try->( 'reset_plugin_config', $mine, 1 ), 'M', 'システム管理者は初期化できる';
    is $try->( 'reset_plugin_config', $other, 0 ), 'M', 'ほかのプラグインの初期化には触らない';
    is $try->( 'save_plugin_config', $mine, 0 ), 'M', 'ほかの操作には触らない';
}
$_->remove for @made; ok !MT->model('author')->count( { name => { like => "$name%" } } ), '片付け';
done_testing;
