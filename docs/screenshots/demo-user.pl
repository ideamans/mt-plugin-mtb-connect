# 撮影用の架空のユーザー（hanako / 山田 花子）を作る。パスワードは標準入力から
use strict; use MT;
my $mt = MT->new or die MT->errstr;
my $pw = <STDIN>; chomp $pw;
my $u = MT->model('author')->load({ name => 'hanako' }) || MT->model('author')->new;
$u->name('hanako'); $u->nickname('山田 花子'); $u->email('hanako@example.com');
$u->type(1); $u->status(1); $u->auth_type('MT'); $u->set_password($pw);
$u->save or die $u->errstr;
my $perm = $u->permissions(0);
$perm->set_these_permissions([qw(sign_in_cms sign_in_data_api)]);
$perm->save or die $perm->errstr;
print $u->id, "\n";
