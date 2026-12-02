package dev.mermaidbench.elkbench

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

class BenchmarkReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        val engine = FlutterEngine(context.applicationContext)
        MethodChannel(engine.dartExecutor.binaryMessenger, "benchmark.done")
            .setMethodCallHandler { _, result ->
                result.success(null)
                pending.finish()
            }
        val arguments = listOf("workload", "forced", "session").map {
            requireNotNull(intent.getStringExtra(it))
        }
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault(), arguments
        )
    }
}
