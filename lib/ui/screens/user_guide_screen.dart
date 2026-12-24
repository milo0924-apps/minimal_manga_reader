import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants/app_constants.dart';
import '../widgets/app_download_card.dart';
import '../widgets/web_share_qr_card.dart';

class UserGuideScreen extends StatelessWidget {
  const UserGuideScreen({super.key});

  static const String webAppUrl = AppConstants.webAppUrl;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('使用說明與教學'),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
            children: [
              const WebShareQrCard(compact: true),
              const SizedBox(height: 14),
          _GuideCard(
            icon: Icons.phone_iphone_rounded,
            title: 'iPhone / iPad 如何把網頁版當成 App 使用（PWA）',
            subtitle: '免安裝 APK、全螢幕無網址列，操作體驗最接近原生 App',
            colorScheme: colorScheme,
            children: [
              const _StepItem(
                step: '1',
                text: '使用 iPhone／iPad 內建的「Safari 瀏覽器」開啟網頁版網址：',
              ),
              const SizedBox(height: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: SelectableText(
                        webAppUrl,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          const ClipboardData(text: webAppUrl),
                        );
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('已複製網頁版網址')),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 15),
                      label: const Text('複製'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              const _StepItem(
                step: '2',
                text: '點擊 Safari 下方工具列（iPad 為右上角）的「分享」圖示（方框加向上箭頭）。',
              ),
              const _StepItem(
                step: '3',
                text: '在選單中往下滑，找到並點擊「加入主畫面」。',
              ),
              const _StepItem(
                step: '4',
                text: '點擊右上角「新增」，桌面就會出現「極簡漫畫」圖示；之後直接從桌面開啟即可全螢幕閱讀！',
              ),
            ],
          ),
          const SizedBox(height: 14),
          _GuideCard(
            icon: Icons.language_rounded,
            title: '網頁模式（內建瀏覽器）使用方法',
            subtitle: '適合有驗證頁面（如包子漫畫）或需登入帳號的網站',
            colorScheme: colorScheme,
            children: const [
              _StepItem(
                step: '1',
                text: '在書架頁或搜尋頁右上角，點擊「地球」圖示即可開啟內建瀏覽器。',
              ),
              _StepItem(
                step: '2',
                text: '可從右上角書籤快速開啟常用網站，或於上方網址列直接輸入任何漫畫／小說網址。',
              ),
              _StepItem(
                step: '3',
                text: '像平常用瀏覽器一樣點進漫畫章節（若遇到人機驗證或登入頁請自行手動完成）。',
              ),
              _StepItem(
                step: '4',
                text: '確認該頁漫畫圖片已顯示後，點擊右下角「提取本頁圖片閱讀」按鈕（輕小說為「提取本頁文字閱讀」），即可一鍵轉入無廣告的原生閱讀器！',
              ),
            ],
          ),
          const SizedBox(height: 14),
          const AppDownloadCard(compact: true),
          const SizedBox(height: 14),
          _GuideCard(
            icon: Icons.desktop_windows_rounded,
            title: 'Windows 電腦專用版（.exe）下載與使用說明',
            subtitle: '直連原生網路，徹底解決網頁版「漫畫櫃」與「嗶哩輕小說」讀取受限問題',
            colorScheme: colorScheme,
            children: const [
              _StepItem(
                step: '1',
                text: '點擊上方「下載 Windows 安裝檔 (.exe)」即可取得最新安裝程式（不需系統管理員權限，一鍵安裝並自動建立捷徑）。',
              ),
              _StepItem(
                step: '2',
                text: '也可選擇「免安裝版 (.zip)」，解壓縮後直接執行資料夾內的 minimal_manga_reader.exe 即可使用。',
              ),
              _StepItem(
                step: '3',
                text: 'Windows 版直接走本機網路請求，不受瀏覽器 CORS 與雲端代理 IP 限制，漫畫櫃與所有來源皆可快速穩定載入。',
              ),
            ],
          ),
          const SizedBox(height: 14),
          _GuideCard(
            icon: Icons.cloud_sync_rounded,
            title: 'Google 帳號跨裝置同步（手機 ↔ iPad／電腦）',
            subtitle: '自動雙向同步書架、歷史紀錄、看到第幾頁與介面設定',
            colorScheme: colorScheme,
            children: const [
              _StepItem(
                step: '1',
                text: '前往「設定 → 跨裝置雲端同步（Google 帳號）」，點擊「使用 Google 帳號登入並同步」。',
              ),
              _StepItem(
                step: '2',
                text: '在另一台裝置（例如 iPad Safari 網頁版）登入同一個 Google 帳號，系統會自動合併兩邊的書架與較新的閱讀進度。',
              ),
              _StepItem(
                step: '3',
                text: '之後每次加書架、翻頁或改設定，約 3 秒後會自動在背景完成同步；每位使用者的帳號資料皆獨立隔離，互不影響。',
              ),
            ],
          ),
          const SizedBox(height: 14),
          _GuideCard(
            icon: Icons.touch_app_rounded,
            title: '閱讀器手勢與大螢幕（Z Fold 6／iPad）技巧',
            subtitle: '流暢閱讀條漫、日漫與暗黑漫的常用操作',
            colorScheme: colorScheme,
            children: const [
              _BulletItem(
                text: '雙指縮放與雙擊放大：條漫模式與日漫模式皆支援雙指放大縮小與雙擊快速放大，放大後點右下角「還原」可立即恢復 1.0x。',
              ),
              _BulletItem(
                text: '喚出工具列：單點螢幕正中央可喚出／隱藏上下工具列（條漫模式限定中央區域，避免滑動誤觸）。',
              ),
              _BulletItem(
                text: '摺疊大螢幕最佳化：條漫可在工具列或設定切換「4:3 比例」或自訂寬度；日漫可開啟「雙頁跨頁」模式。',
              ),
              _BulletItem(
                text: '暗黑漫單話縮圖預覽：開啟後，單話作品詳情頁會直接顯示每頁縮圖，點擊任意縮圖即可直接從該頁開始看。',
              ),
            ],
          ),
          const SizedBox(height: 14),
          _GuideCard(
            icon: Icons.search_rounded,
            title: '搜尋與來源操作小技巧',
            subtitle: '繁簡共用、自訂順序與電腦網頁操作',
            colorScheme: colorScheme,
            children: const [
              _BulletItem(
                text: '繁簡共用搜尋：直接輸入繁體中文即可同時搜尋簡體與繁體書名。',
              ),
              _BulletItem(
                text: '自訂來源順序：在搜尋頁長按來源標籤即可左右拖曳排序，或點擊最右側「⇄」按鈕開啟排序選單。',
              ),
              _BulletItem(
                text: '電腦版快速切換靠後來源：點擊來源列左右兩側的「<」「>」箭頭按鈕，或直接按住滑鼠拖曳即可快速滑動。',
              ),
              _BulletItem(
                text: '電腦版鍵盤快捷鍵：閱讀時可用方向鍵（←／→／↑／↓）、WASD 或空白鍵翻頁／捲動，按 +／-／0 縮放與還原，按 Esc 顯示或退出工具列。',
              ),
              _BulletItem(
                text: '分類自動收合：在搜尋頁往下滑動瀏覽漫畫時，分類列會自動向上收起來騰出畫面空間；往上滑或點收合列即可重新展開。',
              ),
            ],
          ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.colorScheme,
    required this.children,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final ColorScheme colorScheme;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 22, color: colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 12,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const Divider(height: 18),
          ...children,
        ],
      ),
    );
  }
}

class _StepItem extends StatelessWidget {
  const _StepItem({required this.step, required this.text});

  final String step;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            margin: const EdgeInsets.only(top: 1, right: 8),
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Text(
              step,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: colorScheme.onPrimaryContainer,
              ),
            ),
          ),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 13, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

class _BulletItem extends StatelessWidget {
  const _BulletItem({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2, right: 8),
            child: Text('•', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 13, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}
