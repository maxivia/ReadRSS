package com.maxivia.readrss.h3;
import android.app.Activity;
import android.os.Bundle;
import android.widget.TextView;
public final class SetupActivity extends Activity {
 @Override public void onCreate(Bundle b){super.onCreate(b);
 TextView t=new TextView(this);t.setText("ReadRSS HTTP/3\n\n网络助手已安装。\nReadRSS 会按需自动调用，无须单独启动。\n如果文石自动冻结此应用，请在应用管理中取消冻结。\n\nNetwork companion installed. ReadRSS uses it automatically when needed.");t.setTextSize(20);t.setPadding(32,48,32,32);setContentView(t);}
}
