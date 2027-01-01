package MtbConnect::Shared::Token;

# 使い捨てのコードや期限付きのトークンを MT::Session に置く（テーブルを足さない）。PKCE（S256）の照合も。
# ID は値の SHA-256 で、値そのものは保存しない。種別（kind）・有効秒数・値の形は、使う側が決める。
#
# 【共有部品】製品の名前・設定・文言をここに書かない。ほかのプラグインは、パッケージ名を書き換えて写す。
use strict;
use warnings;
use Digest::SHA qw(sha256 sha256_hex);
use MIME::Base64 qw(encode_base64url);
use Crypt::URandom ();

our $CHALLENGE_RE = qr/\A[A-Za-z0-9_-]{43}\z/;
our $VERIFIER_RE  = qr/\A[A-Za-z0-9._~-]{43,128}\z/;

# 発行する。戻り値は値（保存しないので、ここでしか手に入らない）
sub issue {
    my ( $kind, $ttl, $prefix, $bytes, %data ) = @_;
    require MT::Session;
    MT::Session->purge( $kind, $ttl );    # 使われずに残ったものを掃除する
    my $value = $prefix . encode_base64url( Crypt::URandom::urandom($bytes) );
    my $s     = MT::Session->new;
    $s->id( sha256_hex($value) );
    $s->kind($kind);
    $s->start(time);
    $s->duration( time + $ttl );
    $s->set( $_ => $data{$_} ) for keys %data;
    $s->save or die $s->errstr;
    $value;
}

# 有効なら記録（MT::Session）を返す。消さない
sub find {
    my ( $kind, $ttl, $value ) = @_;
    my $s = _load( $kind, $value ) or return undef;
    $s->start + $ttl >= time ? $s : undef;
}

# 一度だけ使う。有効なら @names の値を返す。期限切れでも記録は消す。
# 読んでから消すまでの間に、別のリクエストが同じ値を読めることがある。だから「消せた」1人だけを通す
sub consume {
    my ( $kind, $ttl, $value, @names ) = @_;
    my $s = _load( $kind, $value ) or return undef;
    my %d = map { $_ => scalar $s->get($_) } @names;
    my $fresh = $s->start + $ttl >= time;
    my $n = MT::Session->driver->direct_remove( 'MT::Session', { id => $s->id, kind => $kind } );
    $n && $n > 0 && $fresh ? \%d : undef;
}

sub _load {
    my ( $kind, $value ) = @_;
    return undef unless defined $value && !ref $value && length $value;
    require MT::Session;
    MT::Session->load( { id => sha256_hex($value), kind => $kind } );
}

sub pkce_ok {
    my ( $verifier, $challenge ) = @_;
    return 0 unless defined $verifier && !ref $verifier && $verifier =~ $VERIFIER_RE;
    return 0 unless defined $challenge && $challenge =~ $CHALLENGE_RE;
    encode_base64url( sha256($verifier) ) eq $challenge ? 1 : 0;
}

1;
