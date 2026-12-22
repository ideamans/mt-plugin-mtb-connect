package MtbConnect::CMS;

# 管理画面の許可（__mode=mtb_connect_authorize）。
#
# mtb がブラウザで開く URL:
#   <管理画面>?__mode=mtb_connect_authorize&client=<名前>&code_challenge=<S256>&code_challenge_method=S256
#              [&callback=http://127.0.0.1:<port>/<path>&state=<値>]
#
# - callback あり（ブラウザ方式）: [許可] で接続コードを付けて callback へ 302。callback は 127.0.0.1・[::1] の http か、
#   システム管理者が設定で許可した Web サービスの URL（完全一致。mtb studio など）
# - callback なし（リモート方式）: [許可] で接続コードを画面に出す。利用者が mtb に貼る
#
# サインインしていなければ MT 本体のサインイン画面を通る（LDAP・二段階認証もそのまま）。
# 許可は magic_token 付きの POST だけで行う。
use strict;
use warnings;
use MT::Util ();
use MtbConnect::Code;
use MtbConnect::Settings;
use MtbConnect::Session;

# 戻り先はループバックの IP だけ（localhost は名前解決で別の先へ向けられることがある。RFC 8252 も IP を勧める）
our $CALLBACK_RE = qr{\Ahttp://(?:127\.0\.0\.1|\[::1\]):(\d{1,5})(/[A-Za-z0-9._~/-]*)?\z};
our $STATE_RE    = qr/\A[A-Za-z0-9._~-]{1,200}\z/;

sub plugin { MT->component('MtbConnect') }

sub _p {
    my ( $app, $name ) = @_;
    my $v = scalar $app->param($name);
    defined $v ? $v : '';
}

# 入力を確かめる。だめなら理由（英語の短い語）を返す
sub _check {
    my ($p) = @_;
    return 'code_challenge_method' unless $p->{code_challenge_method} eq 'S256';
    return 'code_challenge'        unless $p->{code_challenge} =~ $MtbConnect::Code::CHALLENGE_RE;
    if ( length $p->{callback} ) {
        if ( my ($port) = $p->{callback} =~ $CALLBACK_RE ) {
            return 'callback' if $port < 1 || $port > 65535;
        }
        elsif ( !MtbConnect::Settings::callback_allowed( $p->{callback} ) ) {
            return 'callback';    # システム管理者が許可した戻り先（完全一致）だけ
        }
        return 'state' unless $p->{state} =~ $STATE_RE;
    }
    elsif ( length $p->{state} ) {
        return 'state' unless $p->{state} =~ $STATE_RE;
    }
    return undef;
}

# mtb が名乗る名前（「<ホスト名> · mtb (<プロファイル>)」）。誰でも好きな名前を付けられるので、
# 「公式ツール（承認済み）」のような文で利用者を安心させられないよう、ホスト名に使う程度の文字に絞る
sub _client_name {
    my ($v) = @_;
    $v =~ s/[^A-Za-z0-9 ._:@()\x{00B7}-]//g;
    $v =~ s/\A\s+|\s+\z//g;
    $v = substr( $v, 0, 100 );
    length $v ? $v : 'mtb';
}

sub _page {
    my ( $app, $param ) = @_;
    my $tmpl = plugin()->load_tmpl('authorize.tmpl') or return $app->error( plugin()->errstr );
    $app->build_page( $tmpl, $param );
}

sub _callback_url {
    my ( $callback, %q ) = @_;
    $callback . '?' . join '&', map { $_ . '=' . MT::Util::encode_url( $q{$_} ) } grep { defined $q{$_} && length $q{$_} } sort keys %q;
}

sub authorize {
    my ($app) = @_;
    my $user = $app->user or return $app->error('Invalid login');
    my $plugin = plugin();

    my %p = map { $_ => _p( $app, $_ ) } qw(client callback state code_challenge code_challenge_method);
    $p{client} = _client_name( $p{client} );

    my %param = (
        %p,
        user_name     => $user->name,
        user_nickname => $user->nickname,
        loopback      => length $p{callback} ? 1 : 0,
        # ループバックでない戻り先（Web サービス）。許可画面に送り先のホストを出す
        external_host => length $p{callback} && $p{callback} !~ $CALLBACK_RE ? ( $p{callback} =~ m{\Ahttps?://([^/]+)} )[0] : '',
        code_ttl_min  => int( MtbConnect::Code::TTL / 60 ),
        verify_code   => MtbConnect::Code::verify_code( $p{code_challenge} ),
    );

    if ( my $bad = _check( \%p ) ) {
        return _page( $app, { %param, error => $plugin->translate(
            'The link is not valid ([_1]). Run the mtb command again to get a new link.', $bad ) } );
    }
    if ( !$user->can_sign_in_data_api ) {
        return _page( $app, { %param, error => $plugin->translate(
            'This user is not allowed to sign in to the Data API. Ask a system administrator to grant the system permission to sign in to the Data API.') } );
    }
    if ( !MtbConnect::Settings::user_allowed($user) ) {
        return _page( $app, { %param, error => $plugin->translate(
            'This user is not allowed to connect mtb. Ask a system administrator (System > Plugins > mtb Connect > Settings).') } );
    }

    # 許可・取りやめは「ボタンの値」と「magic_token の一致」が揃った POST だけ。
    # MT 本体の validate_magic は使わない: サインインした直後の POST（サインイン画面がこのモードの値を
    # 引き継いで送り直すもの）を、それだけで通してしまう。それでは許可画面を見ないまま許可したことになる
    my $action = length _p( $app, 'approve' ) ? 'approve' : length _p( $app, 'cancel' ) ? 'cancel' : '';
    if ( $app->request_method eq 'POST' && $action && !length _p( $app, 'password' ) ) {
        my $token = _p( $app, 'magic_token' );
        unless ( length $token && $token eq ( $app->current_magic || '' ) ) {
            return _page( $app, \%param );    # 古いフォーム・別のサイトからの送信。許可画面を出し直す
        }
        if ( $action eq 'cancel' ) {
            return $app->redirect( _callback_url( $p{callback}, error => 'access_denied', state => $p{state} ) )
                if $param{loopback};
            return _page( $app, { %param, canceled => 1 } );
        }
        my $code = MtbConnect::Code::create(
            author_id      => $user->id,
            code_challenge => $p{code_challenge},
            client         => $p{client},
        );
        $app->log(
            {   message => $plugin->translate(
                    "User '[_1]' (ID:[_2]) approved connecting mtb ([_3]).",
                    $user->name, $user->id, $p{client}
                ),
                level    => MT::Log::INFO(),
                class    => 'author',
                category => 'login_user',
            }
        );
        return $app->redirect( _callback_url( $p{callback}, code => $code, state => $p{state} ) )
            if $param{loopback};
        return _page( $app, { %param, code => $code } );
    }

    _page( $app, \%param );
}

# GET <管理画面>?__mode=mtb_connect_info（サインイン不要）。入っているかと、許可のモードを返す。
# Data API の URL はここでは返さない（サインインした人にだけ、引き換えの応答で渡す）
sub info {
    my ($app) = @_;
    $app->json_result(
        {   plugin        => 'MtbConnect',
            version       => plugin()->version,
            authorizeMode => 'mtb_connect_authorize',
            flows         => [ 'loopback', 'manual' ],
        }
    );
}

# POST <管理画面>?__mode=mtb_connect_token（サインイン不要）。code・codeVerifier・clientId を
# セッションとアクセストークン（と Data API の URL）に引き換える。JSON
sub token {
    my ($app) = @_;
    return $app->json_error( 'Use POST.', 405 ) unless $app->request_method eq 'POST';
    my ( $res, $msg, $status ) = MtbConnect::Session::exchange(
        code      => scalar $app->param('code'),
        verifier  => scalar $app->param('codeVerifier'),
        client_id => scalar $app->param('clientId'),
        base      => $app->base,    # NoHostCheck を付けない（Session::data_api_url）
    );
    return $app->json_error( $msg, $status ) unless $res;
    $app->json_result($res);
}

1;
