package MtbConnect::Shared::Users;

# ユーザーの状態と「使えるユーザー」の設定（all_users・allowed_users・allowed_user_ids）、設定を変えられる人。
#
# 照合は ID で行う。名前で照合すると、システム管理者がユーザー名を付け替えて（許可された人の名前を自分に付けて）通れてしまう。
# 画面の名前は保存のときに ID に直す（clean）。
#
# 【共有部品】製品の名前・設定・文言をここに書かない。ほかのプラグインは、パッケージ名を書き換えて写す。
use strict;
use warnings;
use MT::Util ();

our @KEYS = qw(all_users allowed_users allowed_user_ids);

# 今もサインインできる状態のユーザー（有効で、ロックされていない）。Data API の権限は can_sign_in_data_api で別に見る
sub active {
    my ($id) = @_;
    return undef unless $id;
    require MT::Author;
    my $u = MT->model('author')->load( { id => $id, type => MT::Author::AUTHOR() } );
    $u && $u->is_active && !$u->locked_out ? $u : undef;
}

sub restricted { $_[0]->{all_users} // 1 ? 0 : 1 }

sub allowed {
    my ( $cfg, $user ) = @_;
    return 0 unless $user && $user->id;
    return 1 unless restricted($cfg);
    scalar( grep { $_ == $user->id } @{ $cfg->{allowed_user_ids} || [] } ) ? 1 : 0;
}

# 1行に1つの一覧（空行・重複・前後の空白を除く）
sub lines {
    my ($text) = @_;
    my %seen;
    grep { length && !$seen{$_}++ } map { s/\A\s+|\s+\z//gr } split /\r?\n/, ( defined $text && !ref $text ? $text : '' );
}

sub _by_name { MT->model('author')->load( { name => $_[0], type => 1 } ) }

# 保存する値を整える。見つからない名前は ID にならない（誰も通さない）
sub clean {
    my ($data) = @_;
    $data->{allowed_user_ids} = [ map { $_->id } grep {$_} map { _by_name($_) } lines( $data->{allowed_users} ) ];
    $data->{all_users} = $data->{all_users} ? 1 : 0;
}

# 設定を変えられるのはシステム管理者だけ。MT 本体は「プラグインの管理」の権限でもプラグインの設定を保存させるが、
# 誰が接続できるか・トークンをどこへ送るかを決める設定には広すぎる
sub can_edit {
    my $app  = MT->instance;
    my $user = $app && $app->can('user') ? $app->user : undef;
    $user && $user->is_superuser ? 1 : 0;
}

# 管理画面の「設定の初期化」も、システム管理者だけにする（MT::App::CMS::pre_run のコールバックから呼ぶ。$plugin は MT->component で得たもの）。
# 本体は「プラグインの管理」の権限で初期化させ、保存のときの確認（save_config_filter）も通さない。初期化されると、
# 使えるユーザーの制限が外れて全員に戻ってしまう。pre_run からは止められないので、本体の確認が必ず断る値に変える
sub guard_reset {
    my ( $app, $plugin ) = @_;
    return unless $plugin && ( $app->mode || '' ) eq 'reset_plugin_config';
    my $p = $MT::Plugins{ scalar $app->param('plugin_sig') || '' } or return;
    return unless $p->{object} && $p->{object} == $plugin && !can_edit();
    $app->param( 'magic_token', '' );
    $app->param( 'plugin_sig',  '' );
}

# 設定画面の欄。$id は要素の ID の頭、$label は名前の一覧の見出し（訳す前の文）
sub field {
    my ( $cfg, $id, $label ) = @_;
    my $h     = sub { MT::Util::encode_html( $_[0] ) };
    my $all   = !restricted($cfg);
    my %ids   = map { $_ => 1 } @{ $cfg->{allowed_user_ids} || [] };
    my @lines = lines( $cfg->{allowed_users} );
    my $list  = '';
    for my $n (@lines) {
        my $u = _by_name($n);
        $list .= $u && $ids{ $u->id }
            ? sprintf( qq{<li>%s <span class="text-muted">(ID %d)</span></li>}, $h->($n), $u->id )
            : sprintf( qq{<li class="text-danger">%s <__trans phrase="(user not found; this line lets nobody in)"></li>}, $h->($n) );
    }
    my $out = sprintf
        qq{<div class="form-check"><input type="checkbox" class="form-check-input" id="$id-all-users" name="all_users" value="1" onchange="document.getElementById('$id-users').style.display=this.checked?'none':''"%s><label class="form-check-label" style="font-weight:normal" for="$id-all-users"><__trans phrase="Allow all users"></label></div>\n},
        $all ? ' checked="checked"' : '';
    $out . sprintf
        qq{<div id="$id-users"%s><label for="$id-allowed-users" class="mt-2"><__trans phrase="$label"></label><textarea class="form-control" id="$id-allowed-users" name="allowed_users" rows="5">%s</textarea>%s</div>\n},
        $all ? ' style="display:none"' : '', $h->( join "\n", @lines ), $list ? qq{<ul class="mt-2 mb-0">$list</ul>} : '';
}

1;
