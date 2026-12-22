package MtbConnect::Code;

# 接続コード（認可コード）。管理画面で許可すると発行し、mtb が Data API で引き換える。
#
# - 置き場所は MT::Session の独自の種別 MC（テーブルを足さない）。ID はコードの SHA-256 で、コードそのものは保存しない
# - 5分で失効し、一度しか使えない（引き換えに来たら、照合の成否にかかわらず消す）
# - PKCE（S256）で、コードを求めた mtb だけが引き換えられる。画面に出たコードが漏れても、それだけでは使えない
use strict;
use warnings;
use Digest::SHA qw(sha256 sha256_hex);
use MIME::Base64 qw(encode_base64url);
use Crypt::URandom ();

use constant KIND => 'MC';
use constant TTL  => 300;

our $CODE_RE      = qr/\Amtbc-[A-Za-z0-9_-]{32}\z/;
our $CHALLENGE_RE = qr/\A[A-Za-z0-9_-]{43}\z/;
our $VERIFIER_RE  = qr/\A[A-Za-z0-9._~-]{43,128}\z/;

sub create {
    my (%a) = @_;
    require MT::Session;
    MT::Session->purge( KIND, TTL );    # 引き換えられずに残ったものを掃除する
    my $code = 'mtbc-' . encode_base64url( Crypt::URandom::urandom(24) );
    my $s    = MT::Session->new;
    $s->id( sha256_hex($code) );
    $s->kind(KIND);
    $s->start(time);
    $s->duration( time + TTL );
    $s->set( author_id      => $a{author_id} );
    $s->set( code_challenge => $a{code_challenge} );
    $s->set( client         => $a{client} );
    $s->save or die $s->errstr;
    $code;
}

# 引き換える。有効なら中身（author_id・code_challenge・client）を返し、記録は消す
sub consume {
    my ($code) = @_;
    return undef unless defined $code && !ref $code && $code =~ $CODE_RE;
    require MT::Session;
    my $s = MT::Session->load( { id => sha256_hex($code), kind => KIND } ) or return undef;
    my %d = map { $_ => scalar $s->get($_) } qw(author_id code_challenge client);
    my $fresh = $s->start + TTL >= time;
    $s->remove;
    $fresh ? \%d : undef;
}

# 確認コード（XXXX-XXXX）。code_challenge から mtb と同じ計算で作り、許可画面と mtb の端末の両方に出す。
# 利用者は一致を確かめてから許可する。他人から送られたリンクなら、本人の端末にはこのコードが出ていないので気づける。
# 文字は母音を除いた子音20字（単語にならず、0/O・1/I の取り違えも無い）。mtb の internal/api/connect.go と同じ規則
our $VERIFY_ALPHABET = 'BCDFGHJKLMNPQRSTVWXZ';

sub verify_code {
    my ($challenge) = @_;
    return '' unless defined $challenge && $challenge =~ $CHALLENGE_RE;
    my @b = unpack 'C8', sha256($challenge);
    my $s = join '', map { substr $VERIFY_ALPHABET, $_ % 20, 1 } @b;
    substr( $s, 0, 4 ) . '-' . substr( $s, 4, 4 );
}

sub pkce_ok {
    my ( $verifier, $challenge ) = @_;
    return 0 unless defined $verifier && !ref $verifier && $verifier =~ $VERIFIER_RE;
    return 0 unless defined $challenge && $challenge =~ $CHALLENGE_RE;
    encode_base64url( sha256($verifier) ) eq $challenge ? 1 : 0;
}

1;
