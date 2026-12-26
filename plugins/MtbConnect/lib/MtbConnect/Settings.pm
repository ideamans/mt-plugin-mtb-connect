package MtbConnect::Settings;

# 使えるユーザーの設定（システム > プラグイン > MtbConnect > 設定）。
#
# 「全員に許可する」（既定）か、サインイン名を1行に1人で並べるか。照合は ID で行う。名前で照合すると、
# システム管理者がユーザー名を付け替えて（許可された人の名前を自分に付けて）通れてしまう。
# 画面の名前は保存のときに ID に直す（save_config_filter）。MtbPro の「使えるユーザー」と同じ形。
use strict;
use warnings;
use MT::Util ();

sub _config {
    my $p = MT->component('MtbConnect') or return {};
    $p->get_config_hash('system') || {};
}

sub users_restricted { _config()->{all_users} // 1 ? 0 : 1 }

sub user_allowed {
    my ($user) = @_;
    return 0 unless $user && $user->id;
    return 1 unless users_restricted();
    my %ok = map { $_ => 1 } @{ _config()->{allowed_user_ids} || [] };
    $ok{ $user->id } ? 1 : 0;
}

# Data API の URL の設定（空なら MT の設定から求める）
# 印字できる ASCII だけ（端末の制御文字を mtb に流し込ませない）
our $URL_RE = qr{\Ahttps?://[\x21-\x7e]+\z}i;

sub data_api_url {
    my $v = _config()->{data_api_url};
    defined $v && !ref $v && $v =~ $URL_RE ? $v : '';
}

# 許可する戻り先（Web サービスの callback）。1行に1つ、完全一致で照合する。ここに無い URL へは接続コードを送らない。
# ループバック（mtb のブラウザ方式）はここに書かなくても通る（CMS.pm の $CALLBACK_RE）
our $CALLBACK_URL_RE = qr{\Ahttps?://[A-Za-z0-9.-]+(?::\d{1,5})?(?:/[\x21-\x22\x24-\x3e\x40-\x7e]*)?\z};    # ? と # を含まない

sub allowed_callbacks {
    my $v = _config()->{allowed_callbacks};
    grep { $_ =~ $CALLBACK_URL_RE } _user_lines( ref $v ? '' : $v );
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

# 設定を変えられるのはシステム管理者だけ。MT 本体は「プラグインの管理」の権限でもプラグインの設定を保存させるが、
# この設定は「誰が mtb を接続できるか」と「mtb がトークンを送る先」を決めるので、それでは広すぎる
sub can_edit {
    my $app  = MT->instance;
    my $user = $app && $app->can('user') ? $app->user : undef;
    $user && $user->is_superuser ? 1 : 0;
}

sub save_config_filter {
    my ( $cb, $plugin, $data, $scope ) = @_;
    return 1 unless ( $scope || '' ) eq 'system';
    unless ( can_edit() ) {
        # システム管理者でなければ、送られた値を捨てて今の設定のまま保存させる
        my $cur = _config();
        %$data = map { $_ => $cur->{$_} } qw(all_users allowed_users allowed_user_ids data_api_url allowed_callbacks);
        $data->{all_users} = 1 unless defined $data->{all_users};
        $data->{allowed_callbacks} = $MTB_STUDIO_CALLBACK unless defined $data->{allowed_callbacks};
        return 1;
    }
    my $url = defined $data->{data_api_url} && !ref $data->{data_api_url} ? $data->{data_api_url} : '';
    $url =~ s/\A\s+|\s+\z//g;
    $url =~ s{/v\d+/?\z}{};    # 末尾の /v7 などは落とす（mtb が版を足す）
    $data->{data_api_url} = $url =~ $URL_RE ? $url : '';
    $data->{allowed_callbacks} = join "\n", grep { $_ =~ $CALLBACK_URL_RE }
        _user_lines( ref $data->{allowed_callbacks} ? '' : $data->{allowed_callbacks} );
    my @ids;
    for my $n ( _user_lines( $data->{allowed_users} ) ) {
        my $u = MT->model('author')->load( { name => $n, type => 1 } );
        push @ids, $u->id if $u;
    }
    $data->{allowed_user_ids} = \@ids;
    $data->{all_users}        = $data->{all_users}        ? 1 : 0;
    1;
}

sub _user_lines {
    my ($text) = @_;
    my %seen;
    grep { length && !$seen{$_}++ } map { s/\A\s+|\s+\z//gr } split /\r?\n/, ( defined $text ? $text : '' );
}

sub config_template {
    my ( $plugin, $param, $scope ) = @_;
    my $h     = sub { MT::Util::encode_html( $_[0] ) };
    my $cfg   = _config();
    my $all   = $cfg->{all_users} // 1;
    my %ids   = map { $_ => 1 } @{ $cfg->{allowed_user_ids} || [] };
    my @lines = _user_lines( $cfg->{allowed_users} );
    my $list  = '';
    for my $n (@lines) {
        my $u = MT->model('author')->load( { name => $n, type => 1 } );
        $list .= $u && $ids{ $u->id }
            ? sprintf( qq{<li>%s <span class="text-muted">(ID %d)</span></li>}, $h->($n), $u->id )
            : sprintf( qq{<li class="text-danger">%s <__trans phrase="(user not found; this line lets nobody in)"></li>}, $h->($n) );
    }
    require MtbConnect::Session;
    my $app      = MT->instance;
    my $base     = $app->can('base') ? $app->base( NoHostCheck => 1 ) : '';
    my $guessed  = MtbConnect::Session::_join( $base, MT->config->CGIPath, MT->config->DataAPIScript );
    my $out = can_edit() ? '' : qq{<div class="alert alert-warning"><__trans phrase="Only system administrators can change these settings. Changes you make here are not saved."></div>\n};
    $out .= qq{<h4 class="mt-1 mb-1"><__trans phrase="Data API URL"></h4>\n<p class="text-muted"><__trans phrase="mtb receives this URL after the user approves, and uses it to connect. Leave it empty to use the URL worked out from the Movable Type settings (shown greyed out). Set it when Movable Type is behind a reverse proxy or the Data API is served at another URL."></p>\n};
    $out .= sprintf qq{<div class="form-group"><input type="url" class="form-control" id="mtbconnect-data-api-url" name="data_api_url" value="%s" placeholder="%s"></div>\n},
        $h->( data_api_url() ), $h->($guessed);
    $out .= qq{<h4 class="mt-4 mb-1"><__trans phrase="Users"></h4>\n<p class="text-muted"><__trans phrase="Who can connect mtb to this Movable Type. Only users who can sign in to the Data API are let through in any case."></p>\n};
    $out .= sprintf qq{<div class="form-check"><input type="checkbox" class="form-check-input" id="mtbconnect-all-users" name="all_users" value="1" onchange="mtbconnectUsersToggle()"%s><label class="form-check-label" style="font-weight:normal" for="mtbconnect-all-users"><__trans phrase="Allow all users"></label></div>\n},
        $all ? ' checked="checked"' : '';
    $out .= sprintf qq{<div id="mtbconnect-users"%s><label for="mtbconnect-allowed-users" class="mt-2"><__trans phrase="Sign-in names of the users allowed to connect mtb (one per line)"></label><textarea class="form-control" id="mtbconnect-allowed-users" name="allowed_users" rows="5">%s</textarea>%s</div>\n},
        $all ? ' style="display:none"' : '', $h->( join "\n", @lines ), $list ? qq{<ul class="mt-2 mb-0">$list</ul>} : '';
    $out .= sprintf qq{<h4 class="mt-4 mb-1"><__trans phrase="Allowed callback URLs"></h4>\n<p class="text-muted"><__trans phrase="Web services that may receive the connection code directly after the user approves, one URL per line. Only exact matches are allowed; URLs with ? or # are not saved. Add only services you trust: the code is sent there. The default is mtb studio ([_1]), a web service by ideaman's Inc. for working on Movable Type with an AI agent; it checks that the approval comes from the browser that started the connection. Remove it to stop connections from mtb studio. Leave the list empty if mtb runs only on the users' own computers." params="%s"></p>\n}, $h->($MTB_STUDIO_CALLBACK);
    $out .= sprintf qq{<div class="form-group"><textarea class="form-control" id="mtbconnect-allowed-callbacks" name="allowed_callbacks" rows="3" placeholder="https://studio.example.com/connect/callback">%s</textarea></div>\n},
        $h->( join "\n", allowed_callbacks() );
    $out .= <<'HTML';
<script>
function mtbconnectUsersToggle() {
  document.getElementById('mtbconnect-users').style.display = document.getElementById('mtbconnect-all-users').checked ? 'none' : '';
}
</script>
HTML
    $out;
}

1;
