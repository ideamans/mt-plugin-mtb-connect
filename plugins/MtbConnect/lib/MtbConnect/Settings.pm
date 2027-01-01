package MtbConnect::Settings;

# 使えるユーザーの設定（システム > プラグイン > MtbConnect > 設定）。
#
# 「全員に許可する」（既定）か、サインイン名を1行に1人で並べるか。照合は ID で行う。名前で照合すると、
# システム管理者がユーザー名を付け替えて（許可された人の名前を自分に付けて）通れてしまう。
# 画面の名前は保存のときに ID に直す（save_config_filter）。MtbPro の「使えるユーザー」と同じ形。
use strict;
use warnings;
use MT::Util ();
use MtbConnect::Shared::Url;
use MtbConnect::Shared::Users;

sub _config {
    my $p = MT->component('MtbConnect') or return {};
    $p->get_config_hash('system') || {};
}

sub user_allowed { MtbConnect::Shared::Users::allowed( _config(), $_[0] ) }

# Data API の URL の設定（空なら MT の設定から求める）
sub data_api_url {
    my $v = _config()->{data_api_url};
    MtbConnect::Shared::Url::valid($v) ? $v : '';
}

# 許可する戻り先（Web サービスの callback）。1行に1つ、完全一致で照合する。ここに無い URL へは接続コードを送らない。
# ループバック（mtb のブラウザ方式）はここに書かなくても通る（CMS.pm の $CALLBACK_RE）
our $CALLBACK_URL_RE = qr{\Ahttps?://[A-Za-z0-9.-]+(?::\d{1,5})?(?:/[\x21-\x22\x24-\x3e\x40-\x7e]*)?\z};    # ? と # を含まない

sub allowed_callbacks {
    my $v = _config()->{allowed_callbacks};
    grep { $_ =~ $CALLBACK_URL_RE } MtbConnect::Shared::Users::lines( ref $v ? '' : $v );
}

# 既定値は mtb studio（アイデアマンズが運営する Web サービス）の戻り先（config.yaml の allowed_callbacks の default）。
# システム管理者が消せば信頼しない。既定に入れてよい理由: 接続コードが届くのは studio で、studio は state を接続を始めたブラウザの
# セッションに結び付けて照合する。他人が自分の studio で始めたリンクを許可させられても、許可した人のブラウザにはそのセッションが無いので、
# コードは捨てられる。照合はホストだけでなく URL の完全一致
our $MTB_STUDIO_CALLBACK = 'https://studio.mtbcli.com/connect/callback';

sub callback_allowed {
    my ($url) = @_;
    return 0 unless defined $url && length $url;
    for ( allowed_callbacks() ) { return 1 if $_ eq $url }
    0;
}

sub save_config_filter {
    my ( $cb, $plugin, $data, $scope ) = @_;
    return 1 unless ( $scope || '' ) eq 'system';
    unless ( MtbConnect::Shared::Users::can_edit() ) {
        # システム管理者でなければ、送られた値を捨てて今の設定のまま保存させる
        my $cur = _config();
        %$data = map { $_ => $cur->{$_} } ( @MtbConnect::Shared::Users::KEYS, qw(data_api_url allowed_callbacks) );
        $data->{all_users} = 1 unless defined $data->{all_users};
        $data->{allowed_callbacks} = $MTB_STUDIO_CALLBACK unless defined $data->{allowed_callbacks};
        return 1;
    }
    $data->{data_api_url} = MtbConnect::Shared::Url::clean_api_url( $data->{data_api_url} );
    $data->{allowed_callbacks} = join "\n", grep { $_ =~ $CALLBACK_URL_RE }
        MtbConnect::Shared::Users::lines( ref $data->{allowed_callbacks} ? '' : $data->{allowed_callbacks} );
    MtbConnect::Shared::Users::clean($data);
    1;
}

sub guard_reset { my ( $cb, $app ) = @_; MtbConnect::Shared::Users::guard_reset( $app, MT->component('MtbConnect') ) }

sub config_template {
    my ( $plugin, $param, $scope ) = @_;
    my $h     = sub { MT::Util::encode_html( $_[0] ) };
    my $cfg   = _config();
    my $app      = MT->instance;
    my $base     = $app->can('base') ? $app->base( NoHostCheck => 1 ) : '';
    my $guessed  = MtbConnect::Shared::Url::join_script( $base, MT->config->CGIPath, MT->config->DataAPIScript );
    my $out = MtbConnect::Shared::Users::can_edit() ? '' : qq{<div class="alert alert-warning"><__trans phrase="Only system administrators can change these settings. Changes you make here are not saved."></div>\n};
    $out .= qq{<h4 class="mt-1 mb-1"><__trans phrase="Data API URL"></h4>\n<p class="text-muted"><__trans phrase="mtb receives this URL after the user approves, and uses it to connect. Leave it empty to use the URL worked out from the Movable Type settings (shown greyed out). Set it when Movable Type is behind a reverse proxy or the Data API is served at another URL."></p>\n};
    $out .= sprintf qq{<div class="form-group"><input type="url" class="form-control" id="mtbconnect-data-api-url" name="data_api_url" value="%s" placeholder="%s"></div>\n},
        $h->( data_api_url() ), $h->($guessed);
    $out .= qq{<h4 class="mt-4 mb-1"><__trans phrase="Users"></h4>\n<p class="text-muted"><__trans phrase="Who can connect mtb to this Movable Type. Only users who can sign in to the Data API are let through in any case."></p>\n};
    $out .= MtbConnect::Shared::Users::field( $cfg, 'mtbconnect', 'Sign-in names of the users allowed to connect mtb (one per line)' );
    $out .= sprintf qq{<h4 class="mt-4 mb-1"><__trans phrase="Allowed callback URLs"></h4>\n<p class="text-muted"><__trans phrase="Web services that may receive the connection code directly after the user approves, one URL per line. Only exact matches are allowed; URLs with ? or # are not saved. Add only services you trust: the code is sent there. The default is mtb studio ([_1]), a web service by ideaman's Inc. for working on Movable Type with an AI agent; it checks that the approval comes from the browser that started the connection. Remove it to stop connections from mtb studio. Leave the list empty if mtb runs only on the users' own computers." params="%s"></p>\n}, $h->($MTB_STUDIO_CALLBACK);
    $out .= sprintf qq{<div class="form-group"><textarea class="form-control" id="mtbconnect-allowed-callbacks" name="allowed_callbacks" rows="3" placeholder="https://studio.example.com/connect/callback">%s</textarea></div>\n},
        $h->( join "\n", allowed_callbacks() );
    $out;
}

1;
