package MtbConnect::Plugin;

# 登録の中身（config.yaml の applications から呼ばれる）。
#
# MT 9 未満では何も登録しない。管理画面の UI（MT 9 の admin2025）に載る画面を持つので、版ごとに作り分けない。
# 代わりにプラグイン一覧の説明文を「MT 9 以上に上げてください」に替える（この関数はアプリの初期化のたびに
# 呼ばれるので、一覧を開く前に替わっている）。
use strict;
use warnings;

our $MIN_MT_MAJOR = 9;

sub supported { int( MT->version_number ) >= $MIN_MT_MAJOR }

sub plugin { MT->component('MtbConnect') }

sub _unsupported {
    my ($plugin) = @_;
    return 0 if supported();
    my $v = MT->version_id;
    $v =~ s/[^\w.\-]//g;
    $plugin->{registry}{description} =
        qq{<__trans phrase="mtb Connect requires Movable Type 9 or later and does nothing on this version ([_1]). Upgrade Movable Type to 9 or later, or remove this plugin." params="$v">};
    1;
}

sub cms_app {
    my ($plugin) = @_;
    return {} if _unsupported($plugin);
    +{  methods => {
            mtb_connect_authorize => {
                code           => '$MtbConnect::MtbConnect::CMS::authorize',
                requires_login => 1,
            },
            # mtb との口はすべて管理画面の URL に置く。プロファイルを作る時点で利用者が知っているのは管理画面の URL だけで、
            # Data API の URL は許可のあとにこちらが教えるため。info・token はサインイン不要で JSON を返す
            mtb_connect_info => {
                code           => '$MtbConnect::MtbConnect::CMS::info',
                requires_login => 0,
            },
            mtb_connect_token => {
                code           => '$MtbConnect::MtbConnect::CMS::token',
                requires_login => 0,
            },
        },
    };
}

1;
