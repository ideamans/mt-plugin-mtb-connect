package MtbConnect::Session;

# 接続コードを Data API のセッション（remember）とアクセストークンに引き換える（管理画面のモード mtb_connect_token）。
#
# 作るものは本体の POST /authentication と同じ（MT::App::DataAPI::make_session・make_access_token と同じ中身）。
# 管理画面のアプリからは make_session（DataAPI のメソッド）を呼べないので、同じものをここで作る。
# だから以降の POST /token（取り直し）・DELETE /authentication（サインアウト）は本体のまま動く。
use strict;
use warnings;
use MtbConnect::Code;
use MtbConnect::Settings;

sub plugin { MT->component('MtbConnect') }

# 戻り値: ( \%result ) か ( undef, $message, $status )
sub exchange {
    my (%a) = @_;    # code・verifier・client_id・base（Data API の URL を求めるときの土台）
    my $client_id = defined $a{client_id} ? $a{client_id} : '';
    return ( undef, 'clientId is required.', 400 ) unless $client_id =~ /\A[\w-]+\z/;

    my $data = MtbConnect::Code::consume( $a{code} )
        or return ( undef,
        'The connection code is not valid, has expired or has already been used. Approve again in the admin screen.', 401 );
    MtbConnect::Code::pkce_ok( $a{verifier}, $data->{code_challenge} )
        or return ( undef, 'The connection code was not issued to this client (codeVerifier does not match).', 401 );

    require MT::Author;
    my $author = MT->model('author')->load( { id => $data->{author_id}, type => MT::Author::AUTHOR() } );
    return ( undef, 'Invalid login', 401 ) if !$author || !$author->is_active || $author->locked_out;
    return ( undef,
        'This user is not allowed to sign in to the Data API. Ask a system administrator to grant the system permission to sign in to the Data API.',
        403 )
        unless $author->can_sign_in_data_api;
    return ( undef, 'This user is not allowed to connect mtb. Ask a system administrator (System > Plugins > mtb Connect > Settings).', 403 )
        unless MtbConnect::Settings::user_allowed($author);

    require MT::Session;
    require MT::Util::UniqueID;
    my $session = MT::Session->new;
    $session->id( MT::Util::UniqueID::create_session_id() );
    $session->kind('DS');    # DataAPI Session（MT::App::DataAPI::session_kind）
    $session->start(time);
    $session->set( author_id          => $author->id );
    $session->set( client_id          => $client_id );
    $session->set( magic_token        => MT::Util::UniqueID::create_magic_token() );
    $session->set( remember           => 1 );
    $session->set( mtb_connect_client => $data->{client} );
    $session->save or return ( undef, 'Could not create a session.', 500 );

    require MT::AccessToken;
    my $token = MT->model('accesstoken')->new;
    $token->set_values( { id => MT::Util::UniqueID::create_magic_token(), session_id => $session->id, start => time } );
    $token->save or return ( undef, 'Could not create an access token.', 500 );

    MT->log(
        {   message => plugin()->translate(
                "User '[_1]' (ID:[_2]) connected mtb ([_3]) and signed in via data api.",
                $author->name, $author->id, $data->{client}
            ),
            level     => MT::Log::INFO(),
            class     => 'author',
            category  => 'login_user',
            author_id => $author->id,
        }
    );

    return {
        sessionId   => $session->id,
        accessToken => $token->id,
        expiresIn   => MT::AccessToken::ttl(),
        remember    => \1,    # JSON の true（管理画面の to_json は boolean のオブジェクトを書けない）
        username    => $author->name,
        userId      => $author->id + 0,
        dataApiUrl  => data_api_url( $a{base} ),
    };
}

# Data API の URL。設定（システム > プラグイン > MtbConnect > 設定）にあればそれ、無ければ MT の設定
# （CGIPath・DataAPIScript）から求める。リバースプロキシや PSGI で実際の URL が違うときのために設定を持つ。
#
# 求めるときの $base は、Host ヘッダが信頼できるホスト（TrustedHosts）のときだけ値がある（NoHostCheck を付けない）。
# 付けると、引き換えに来た人が Host ヘッダで好きなホストの URL を返させられる。分からなければ空を返し、
# mtb は利用者が入力した管理画面の URL から推測する
sub data_api_url {
    my ($base) = @_;
    my $set = MtbConnect::Settings::data_api_url();
    return $set if length $set;
    my $url = _join( $base, MT->config->CGIPath, MT->config->DataAPIScript );
    $url =~ $MtbConnect::Settings::URL_RE ? $url : '';
}

sub _join {
    my ( $base, $path, $script ) = @_;
    $path = '/' unless defined $path && length $path;
    $path .= '/' unless $path =~ m{/\z};
    $path .= $script;
    return $path if $path =~ m{\Ahttps?://}i;
    $base = '' unless defined $base;
    $base =~ s{/+\z}{};
    $base . $path;
}

1;
