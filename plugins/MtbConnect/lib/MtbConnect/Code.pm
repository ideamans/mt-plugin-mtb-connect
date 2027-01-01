package MtbConnect::Code;

# 接続コード（認可コード）。管理画面で許可すると発行し、mtb が Data API で引き換える。
#
# - 置き場所は MT::Session の独自の種別 MC（テーブルを足さない）。ID はコードの SHA-256 で、コードそのものは保存しない
# - 5分で失効し、一度しか使えない（引き換えに来たら、照合の成否にかかわらず消す）
# - PKCE（S256）で、コードを求めた mtb だけが引き換えられる。画面に出たコードが漏れても、それだけでは使えない
use strict;
use warnings;
use Digest::SHA qw(sha256);
use MtbConnect::Shared::Token;

use constant KIND => 'MC';
use constant TTL  => 300;

our $CODE_RE      = qr/\Amtbc-[A-Za-z0-9_-]{32}\z/;
our $CHALLENGE_RE = $MtbConnect::Shared::Token::CHALLENGE_RE;

sub create {
    my (%a) = @_;
    MtbConnect::Shared::Token::issue( KIND, TTL, 'mtbc-', 24, map { $_ => $a{$_} } qw(author_id code_challenge client) );
}

# 引き換える。有効なら中身（author_id・code_challenge・client）を返し、記録は消す。同時に来ても通るのは1人だけ
sub consume {
    my ($code) = @_;
    return undef unless defined $code && !ref $code && $code =~ $CODE_RE;
    MtbConnect::Shared::Token::consume( KIND, TTL, $code, qw(author_id code_challenge client) );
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

sub pkce_ok { MtbConnect::Shared::Token::pkce_ok(@_) }

1;
