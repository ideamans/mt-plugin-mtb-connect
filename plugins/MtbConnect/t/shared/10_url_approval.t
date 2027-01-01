# 共有部品 Url・Approval。DB は使わない
use strict; use warnings; use utf8;
use FindBin; use lib "$FindBin::Bin/../../lib";
use Test::More;
binmode Test::More->builder->$_, ":utf8" for qw(output failure_output todo_output);
use MT;
use MtbConnect::Shared::Url;
use MtbConnect::Shared::Approval;

*clean = \&MtbConnect::Shared::Url::clean_api_url;
*join_script = \&MtbConnect::Shared::Url::join_script;
my $u = 'https://a.example/mt/mt-data-api.cgi';
is clean($_), $u, "末尾を落とす: $_" for $u, "$u/", "$u/v7", "$u/v7/", "$u//v7//", " $u/v10 \n";
is clean($_), '', '使えない値は空: ' . ( defined $_ ? $_ =~ s/[^ -~]/?/gr : 'undef' ) for undef, '', 'mt-data-api.cgi', 'javascript:alert(1)', "https://a.example/\e[31m", "https://a.example/a b", "https://a.example/\nhttps://b.example/", [$u];
is clean('https://a.example/v7x'), 'https://a.example/v7x', '版でないものは落とさない';
is join_script( 'https://a.example', '/mt/', 'x.cgi' ), 'https://a.example/mt/x.cgi', '組み立て';
is join_script( 'https://a.example/', '/mt', 'x.cgi' ), 'https://a.example/mt/x.cgi', '区切りの / を補う・重ねない';
is join_script( 'https://a.example', undef, 'x.cgi' ), 'https://a.example/x.cgi', 'CGIPath が無い';
is join_script( 'https://evil.example', 'https://a.example/mt/', 'x.cgi' ), 'https://a.example/mt/x.cgi', 'CGIPath が URL なら base を使わない';
ok !MtbConnect::Shared::Url::valid( join_script( undef, '/mt/', 'x.cgi' ) ), 'base が無ければ URL にならない';

{ package FakeApp; sub new { my ( $c, %p ) = @_; bless {%p}, $c } sub param { $_[0]{p}{ $_[1] } } sub request_method { $_[0]{m} } sub current_magic { $_[0]{magic} } }
sub action { my ( $m, $magic, %p ) = @_; MtbConnect::Shared::Approval::action( FakeApp->new( m => $m, magic => $magic, p => \%p ) ) }
is action( POST => 'M', approve => 1, magic_token => 'M' ), 'approve', '許可する';
is action( POST => 'M', cancel => 1, magic_token => 'M' ), 'cancel', 'キャンセル';
is action( GET => 'M', approve => 1, magic_token => 'M' ), '', 'GET では許可しない';
is action( POST => 'M', approve => 1 ), '', 'magic_token が無い';
is action( POST => 'M', approve => 1, magic_token => 'X' ), '', 'magic_token が違う';
is action( POST => 'M', approve => 1, magic_token => ['M'] ), '', 'magic_token が文字列でない';
is action( POST => undef, approve => 1, magic_token => '' ), '', 'サインインしていない（空どうしを一致とみなさない）';
is action( POST => '', approve => 1, magic_token => '' ), '', '空どうしを一致とみなさない';
is action( POST => 'M', approve => 1, magic_token => 'M', password => 'x' ), '', 'サインイン画面からの送り直しでは許可しない';
is action( POST => 'M', magic_token => 'M' ), '', 'ボタンが押されていない';

is MtbConnect::Shared::Approval::back_url( 'http://127.0.0.1:1/cb', state => 'a&b=c #', code => 'X', error => '', iss => undef ), 'http://127.0.0.1:1/cb?code=X&state=a%26b%3Dc%20%23', '戻り先（値を符号化し、空は付けない）';
done_testing;
