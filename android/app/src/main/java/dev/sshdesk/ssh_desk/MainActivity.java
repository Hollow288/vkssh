package dev.sshdesk.ssh_desk;

import android.app.Activity;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.provider.OpenableColumns;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import java.io.*;
import java.util.*;
import java.security.*;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;

public class MainActivity extends FlutterActivity {
    private static final String ALIAS = "desk.local.v1";
    private final ApkUpdater apkUpdater = new ApkUpdater(this);
    private MethodChannel.Result pending;
    private File source;
    private int readLimit;
    private File local() throws IOException {
        File dir = new File(getFilesDir(),"transfer");
        if (!dir.isDirectory() && !dir.mkdirs()) throw new IOException("本地目录不可用");
        return dir;
    }
    private Map<String,String> storage() throws Exception {
        KeyStore store = KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        File wrapped = new File(getFilesDir(),"desk.key");
        if (!store.containsAlias(ALIAS)) {
            if (wrapped.exists()) throw new GeneralSecurityException("密钥库已更改");
            KeyGenerator gen = KeyGenerator.getInstance("AES","AndroidKeyStore");
            gen.init(new KeyGenParameterSpec.Builder(ALIAS,KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256).build());
            gen.generateKey();
        }
        Key key = store.getKey(ALIAS,null);
        Cipher aes = Cipher.getInstance("AES/GCM/NoPadding");
        byte[] raw;
        if(!wrapped.exists()){
            if(new File(getFilesDir(),"desk.sqlite").exists()) throw new GeneralSecurityException("缺少本地密钥");
            raw = new byte[32];new SecureRandom().nextBytes(raw);
            aes.init(Cipher.ENCRYPT_MODE,key);
            try(FileOutputStream output = new FileOutputStream(wrapped)){
                output.write(aes.getIV());output.write(aes.doFinal(raw));output.getFD().sync();
            }
        }else{
            byte[] iv=new byte[12], encrypted=new byte[48];
            try(DataInputStream input = new DataInputStream(new FileInputStream(wrapped))){
                input.readFully(iv); input.readFully(encrypted);
            }
            aes.init(Cipher.DECRYPT_MODE,key,new GCMParameterSpec(128,iv));raw=aes.doFinal(encrypted);
        }
        Map<String,String> state=new HashMap<>();
        state.put("dir",getFilesDir().getAbsolutePath());state.put("home",local().getAbsolutePath());
        state.put("key",Base64.encodeToString(raw,Base64.NO_WRAP));Arrays.fill(raw,(byte)0);return state;
    }
    @Override public void configureFlutterEngine(FlutterEngine engine){
        super.configureFlutterEngine(engine);
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), "dev.vkssh/android_update")
            .setMethodCallHandler((call, result) -> {
                try {
                    switch (call.method) {
                        case "downloadPath": result.success(apkUpdater.downloadPath()); break;
                        case "install": apkUpdater.install(result); break;
                        default: result.notImplemented();
                    }
                } catch (IOException e) {
                    result.error("update_file", e.getMessage(), null);
                }
            });
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),"dev.vkssh/device").setMethodCallHandler((call,result)->{
            try{
                if("storage".equals(call.method)){result.success(storage());return;}
                if("openUrl".equals(call.method)){
                    try{
                        String raw = call.arguments instanceof String ? ((String) call.arguments).trim() : "";
                        Uri target = Uri.parse(raw);
                        String scheme = target.getScheme();
                        if(scheme == null || (!"http".equalsIgnoreCase(scheme) && !"https".equalsIgnoreCase(scheme)) || target.getHost() == null || target.getHost().isEmpty()){
                            result.success(false);return;
                        }
                        Intent view = new Intent(Intent.ACTION_VIEW, target);
                        view.addCategory(Intent.CATEGORY_BROWSABLE);
                        startActivity(view);
                        result.success(true);
                    }catch(Exception ignored){
                        result.success(false);
                    }
                    return;
                }
                if(pending!=null){result.error("busy","文件操作未完成",null);return;}
                if("import".equals(call.method)||"readDocument".equals(call.method)){
                    Intent open = new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE);
                    boolean read="readDocument".equals(call.method);
                    if(read)readLimit=(int)call.arguments;
                    pending=result;startActivityForResult(open,read?53:51);return;
                }
                if("export".equals(call.method)){
                    source=new File((String)call.arguments).getCanonicalFile();
                    if(!source.getPath().startsWith(local().getCanonicalPath()+File.separator))throw new IOException("禁止导出该路径");
                    Intent save = new Intent(Intent.ACTION_CREATE_DOCUMENT).setType("application/octet-stream").addCategory(Intent.CATEGORY_OPENABLE);
                    save.putExtra(Intent.EXTRA_TITLE,source.getName());pending=result;startActivityForResult(save,52);return;
                }
                result.notImplemented();
            }catch(Exception e){pending=null;result.error("device",e.getMessage(),null);}
        });
    }
    @Override protected void onActivityResult(int request,int status,Intent data){
        super.onActivityResult(request,status,data);
        apkUpdater.onActivityResult(request);
        if((request!=51&&request!=52&&request!=53)||pending==null)return;
        final MethodChannel.Result result=pending;pending=null;
        if(status!=Activity.RESULT_OK||data==null||data.getData()==null){result.success(null);return;}
        final Uri uri=data.getData();final File original=source;
        final int limit=readLimit;
        new Thread(()->{
            try{
                if(!"content".equals(uri.getScheme()))throw new IOException("文件来源无效");
                if(request==53){
                    // Private keys and config documents must never appear in the SFTP transfer list.
                    try(InputStream input=getContentResolver().openInputStream(uri);
                        ByteArrayOutputStream bytes=new ByteArrayOutputStream()){
                        byte[] buf=new byte[8192];int n;
                        while((n=input.read(buf))!=-1){
                            if(bytes.size()+n>limit)throw new IOException("文件过大");
                            bytes.write(buf,0,n);
                        }
                        final String text=bytes.toString("UTF-8");
                        runOnUiThread(()->result.success(text));return;
                    }
                }
                File dest=original;
                if(request==51){
                    String name="import";
                    try(Cursor c=getContentResolver().query(uri,new String[]{OpenableColumns.DISPLAY_NAME},null,null,null)){
                        if(c!=null&&c.moveToFirst())name=c.getString(0);
                    }
                    if(name==null||name.isEmpty()||!name.equals(new File(name).getName())||name.equals(".")||name.equals(".."))throw new IOException("文件名无效");
                    dest=new File(local(),name);
                    for(int i=1;!dest.createNewFile();i++)dest=new File(local(),i+"-"+name);
                }
                try(InputStream input=request==51?getContentResolver().openInputStream(uri):new FileInputStream(original);
                    OutputStream output=request==51?new FileOutputStream(dest):getContentResolver().openOutputStream(uri,"wt")){
                    byte[] buf=new byte[65536];int n;while((n=input.read(buf))!=-1)output.write(buf,0,n);
                }
                final String path=dest.getAbsolutePath();runOnUiThread(()->result.success(path));
            }catch(Exception e){runOnUiThread(()->result.error("file",e.getMessage(),null));}
        }).start();
    }
}
