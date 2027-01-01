package MtbConnect::Shared::Url;

# Data API の URL の組み立てと検査。
#
# 【共有部品】製品の名前・設定・文言をここに書かない。ほかのプラグインは、パッケージ名を書き換えて写す。
use strict;
use warnings;

# 印字できる ASCII だけ（端末の制御文字を流し込ませない）
our $HTTP_RE = qr{\Ahttps?://[\x21-\x7e]+\z}i;

sub valid { defined $_[0] && !ref $_[0] && $_[0] =~ $HTTP_RE ? 1 : 0 }

# $path（MT の CGIPath）が http で始まれば、$base は使わない
sub join_script {
    my ( $base, $path, $script ) = @_;
    $path = '/' unless defined $path && length $path;
    $path .= '/' unless $path =~ m{/\z};
    $path .= $script;
    return $path if $path =~ m{\Ahttps?://}i;
    $base = '' unless defined $base;
    $base =~ s{/+\z}{};
    $base . $path;
}

# 設定に入力された Data API の URL。末尾の / と /v7 などは落とす（使う側が版を足す）。使えない値は空
sub clean_api_url {
    my ($v) = @_;
    $v = '' if !defined $v || ref $v;
    $v =~ s/\A\s+|\s+\z//g;
    $v =~ s{/+(?:v\d+/*)?\z}{};
    valid($v) ? $v : '';
}

1;
