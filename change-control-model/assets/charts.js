(function () {
  /* ---------- Mermaid: 流程图与状态机 ---------- */
  if (window.mermaid) {
    mermaid.initialize({
      startOnLoad: false,
      theme: 'base',
      securityLevel: 'loose',
      fontFamily: '"Microsoft YaHei", "PingFang SC", sans-serif',
      themeVariables: {
        background: '#FFFFFF',
        primaryColor: '#F7F4EE',
        primaryTextColor: '#1B1C1E',
        primaryBorderColor: '#C9C2B6',
        secondaryColor: '#F1EEE7',
        tertiaryColor: '#FBFAF6',
        lineColor: '#8A8378',
        textColor: '#1B1C1E',
        fontSize: '14px',
        edgeLabelBackground: '#FFFFFF',
        clusterBkg: '#FFFFFF'
      },
      flowchart: { curve: 'basis', useMaxWidth: true, htmlLabels: true, padding: 14 },
      stateDiagram: { useMaxWidth: true }
    });
    mermaid.run({ querySelector: '.mermaid' }).catch(function (err) {
      console.error('mermaid render error', err);
    });
  }

  /* ---------- ECharts: 变更代价随阶段放大（示意） ---------- */
  if (window.echarts) {
    var style = getComputedStyle(document.documentElement);
    var accent = style.getPropertyValue('--accent').trim();
    var accent2 = style.getPropertyValue('--accent2').trim();
    var ink = style.getPropertyValue('--ink').trim();
    var muted = style.getPropertyValue('--muted').trim();
    var rule = style.getPropertyValue('--rule').trim();

    var el = document.getElementById('chart-cost');
    if (!el) return;

    var chart = echarts.init(el, null, { renderer: 'svg' });
    var stages = ['需求阶段', '设计阶段', '开发阶段', '测试阶段', '投产后'];
    var costs = [1, 3, 10, 30, 100];
    var maxCost = Math.max.apply(null, costs);

    chart.setOption({
      animation: false,
      grid: { left: 8, right: 64, top: 16, bottom: 8, containLabel: true },
      tooltip: {
        trigger: 'axis',
        axisPointer: { type: 'shadow' },
        appendToBody: true,
        backgroundColor: '#FFFFFF',
        borderColor: rule,
        textStyle: { color: ink, fontSize: 12 },
        formatter: function (p) {
          var d = p[0];
          return d.name + '<br/>相对代价：<b>&times;' + d.value + '</b>';
        }
      },
      xAxis: {
        type: 'value',
        max: maxCost * 1.25,
        axisLine: { show: false },
        axisTick: { show: false },
        axisLabel: { show: false },
        splitLine: { lineStyle: { color: rule, type: 'dashed' } }
      },
      yAxis: {
        type: 'category',
        data: stages,
        axisLine: { lineStyle: { color: rule } },
        axisTick: { show: false },
        axisLabel: { color: muted, fontSize: 12 }
      },
      series: [{
        type: 'bar',
        data: costs.map(function (v, i) {
          return {
            value: v,
            itemStyle: {
              color: i === costs.length - 1 ? accent : accent2,
              borderRadius: [0, 2, 2, 0]
            }
          };
        }),
        barWidth: 22,
        label: {
          show: true,
          position: 'right',
          formatter: '×{c}',
          color: ink,
          fontSize: 12,
          fontFamily: 'JetBrainsMono, monospace',
          fontWeight: 700
        }
      }]
    });

    window.addEventListener('resize', function () { chart.resize(); });
  }
})();
