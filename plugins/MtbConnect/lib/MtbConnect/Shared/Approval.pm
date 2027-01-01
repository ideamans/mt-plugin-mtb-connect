package MtbConnect::Shared::Approval;

# 管理画面の許可画面で、ボタンが本当に押されたかの判定と、戻り先の URL。
#
# 本体の validate_magic は使わない: サインインした直後の POST（サインイン画面がこのモードの値を引き継いで送り直すもの）を、
# それだけで通してしまう。それでは許可画面を見ないまま許可したことになる（mtb Connect の最初の版で起きた）。
#
# 【共有部品】製品の名前・設定・文言をここに書かない。ほかのプラグインは、パッケージ名を書き換えて写す。
use strict;
use warnings;
use MT::Util ();

sub _p {
    my ( $app, $name ) = @_;
    my $v = scalar $app->param($name);
    defined $v && !ref $v ? $v : '';
}

# 'approve'・'cancel'、どちらでもなければ ''（許可画面を出す）。
# 「ボタンの値」と「magic_token の一致」が揃った POST だけを認める。パスワードが付いていればサインイン画面からの送信
sub action {
    my ($app) = @_;
    return '' unless ( $app->request_method || '' ) eq 'POST' && !length _p( $app, 'password' );
    my ( $token, $magic ) = ( _p( $app, 'magic_token' ), $app->current_magic );
    return '' unless length $token && defined $magic && $token eq $magic;
    length _p( $app, 'approve' ) ? 'approve' : length _p( $app, 'cancel' ) ? 'cancel' : '';
}

# 戻り先に値を付ける。空の値は付けない。戻り先そのものは、使う側が先に確かめておく
sub back_url {
    my ( $url, %q ) = @_;
    $url . '?' . join '&', map { $_ . '=' . MT::Util::encode_url( $q{$_} ) } grep { defined $q{$_} && length $q{$_} } sort keys %q;
}

1;
