package dev.sshdesk.ssh_desk;

import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import androidx.core.content.FileProvider;
import io.flutter.plugin.common.MethodChannel;
import java.io.File;
import java.io.IOException;
import java.util.Arrays;
import java.util.HashSet;

public final class ApkUpdater {
    private static final int INSTALL_PERMISSION_REQUEST = 54;
    private static final String APK_MIME_TYPE = "application/vnd.android.package-archive";
    private final Activity activity;
    private MethodChannel.Result permissionResult;

    ApkUpdater(Activity activity) {
        this.activity = activity;
    }

    private File apkFile() {
        return new File(new File(activity.getCacheDir(), "updates"), "update.apk");
    }

    String downloadPath() throws IOException {
        File apk = apkFile();
        File directory = apk.getParentFile();
        if (!directory.isDirectory() && !directory.mkdirs()) {
            throw new IOException("无法创建更新下载目录");
        }
        return apk.getAbsolutePath();
    }

    void install(MethodChannel.Result result) {
        new Thread(() -> {
            try {
                validateArchive(apkFile());
                activity.runOnUiThread(() -> requestInstall(result));
            } catch (UpdateException e) {
                activity.runOnUiThread(() -> result.error(e.code, e.getMessage(), null));
            } catch (Exception e) {
                activity.runOnUiThread(() -> result.error("invalid_update", "无法读取 APK", null));
            }
        }, "vkssh-apk-check").start();
    }

    @SuppressWarnings("deprecation") // API 26 and 27 use GET_SIGNATURES and versionCode.
    private void validateArchive(File apk) throws PackageManager.NameNotFoundException, UpdateException {
        PackageManager manager = activity.getPackageManager();
        boolean modernSignatures = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P;
        int flags = modernSignatures ? PackageManager.GET_SIGNING_CERTIFICATES : PackageManager.GET_SIGNATURES;
        PackageInfo archive = manager.getPackageArchiveInfo(apk.getAbsolutePath(), flags);
        if (archive == null) {
            throw new UpdateException("invalid_update", "无法读取 APK，请重新下载");
        }
        String packageName = activity.getPackageName();
        if (!packageName.equals(archive.packageName)) {
            throw new UpdateException("wrong_package", "安装包与当前应用的包名不一致");
        }
        PackageInfo installed = manager.getPackageInfo(packageName, flags);
        long installedVersion = modernSignatures ? installed.getLongVersionCode() : installed.versionCode;
        long archiveVersion = modernSignatures ? archive.getLongVersionCode() : archive.versionCode;
        if (archiveVersion <= installedVersion) {
            throw new UpdateException("old_update", "安装包的版本号没有高于当前版本");
        }
        if (!sameSigner(installed, archive)) {
            throw new UpdateException("signing_mismatch", "安装包签名与当前版本不同，无法覆盖安装。请先保留当前应用和数据。");
        }
    }

    @SuppressWarnings("deprecation") // API 26 and 27 use PackageInfo.signatures.
    private boolean sameSigner(PackageInfo installed, PackageInfo archive) {
        Signature[] current;
        Signature[] candidate;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            if (installed.signingInfo == null || archive.signingInfo == null) {
                return false;
            }
            current = installed.signingInfo.getApkContentsSigners();
            candidate = archive.signingInfo.getApkContentsSigners();
        } else {
            current = installed.signatures;
            candidate = archive.signatures;
        }
        return current != null && current.length > 0 && candidate != null
            && new HashSet<>(Arrays.asList(current)).equals(new HashSet<>(Arrays.asList(candidate)));
    }

    @SuppressWarnings("deprecation") // FlutterActivity forwards the system settings result here.
    private void requestInstall(MethodChannel.Result result) {
        if (activity.getPackageManager().canRequestPackageInstalls()) {
            openInstaller(result);
            return;
        }
        if (permissionResult != null) {
            result.error("install_busy", "正在等待安装权限", null);
            return;
        }
        Intent settings = new Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.fromParts("package", activity.getPackageName(), null)
        );
        try {
            permissionResult = result;
            activity.startActivityForResult(settings, INSTALL_PERMISSION_REQUEST);
        } catch (RuntimeException e) {
            permissionResult = null;
            result.error("install_permission", "请在系统设置中允许 vkssh 安装应用，然后重试", null);
        }
    }

    void onActivityResult(int requestCode) {
        if (requestCode != INSTALL_PERMISSION_REQUEST || permissionResult == null) {
            return;
        }
        MethodChannel.Result result = permissionResult;
        permissionResult = null;
        if (activity.getPackageManager().canRequestPackageInstalls()) {
            openInstaller(result);
        } else {
            result.error("install_permission", "请允许 vkssh 安装应用，然后重试", null);
        }
    }

    private void openInstaller(MethodChannel.Result result) {
        try {
            Uri uri = FileProvider.getUriForFile(
                activity, activity.getPackageName() + ".update-files", apkFile()
            );
            Intent install = new Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, APK_MIME_TYPE)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            activity.startActivity(install);
            result.success(null);
        } catch (RuntimeException e) {
            result.error("installer_unavailable", "无法打开安卓安装器", null);
        }
    }

    private static final class UpdateException extends Exception {
        final String code;

        UpdateException(String code, String message) {
            super(message);
            this.code = code;
        }
    }

    public static final class UpdateFiles extends FileProvider {}
}
