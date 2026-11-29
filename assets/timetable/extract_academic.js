(function (mode) {
    function clean(value) { return String(value || '').replace(/\u00a0/g, ' ').replace(/\s+/g, ' ').trim(); }
    function cells(row) { return Array.prototype.map.call(row.cells, function (c) { return clean(c.innerText || c.textContent); }); }
    function table(required) {
        var tables = document.querySelectorAll('table');
        for (var t = 0; t < tables.length; t++) {
            var rows = tables[t].rows;
            for (var r = 0; r < Math.min(rows.length, 5); r++) {
                var header = cells(rows[r]);
                if (required.every(function (name) { return header.indexOf(name) >= 0; })) {
                    return {header: header, rows: Array.prototype.slice.call(rows, r + 1).map(cells)};
                }
            }
        }
        return null;
    }
    function value(row, header, name) { var i = header.indexOf(name); return i >= 0 ? (row[i] || '') : ''; }
    function semester() {
        var inputs = document.querySelectorAll('input');
        var result = {id: '', label: ''};
        Array.prototype.forEach.call(inputs, function (e) {
            if ((e.name === 'semester.id' || /Semester$/.test(e.id || '')) && /^\d+$/.test(e.value || '')) result.id = e.value;
            if (/^\d{4}\s*-\s*\d{4}学年[12]学期$/.test(e.value || '')) result.label = clean(e.value);
        });
        if (!result.id) {
            var inline = Array.prototype.map.call(document.scripts,function(e){return e.textContent;}).join('\n');
            var match = /semesterCalendar\(\{[\s\S]{0,400}?value\s*:\s*["'](\d+)["']/.exec(inline);
            if (match) result.id = match[1];
        }
        return result;
    }
    try {
        if (location.hostname !== 'jwxt.ahstu.edu.cn') return JSON.stringify({ok:false, reason:'login'});
        // An early page callback may arrive before the last table rows are parsed.
        if (document.readyState === 'loading') return JSON.stringify({ok:false, reason:'document_loading'});
        var body = clean(document.body && document.body.innerText);
        if (/请不要过快点击|访问过于频繁/.test(body)) return JSON.stringify({ok:false,reason:'rate_limited'});
        if (/身份认证|输入登录密码/.test(body) && !/我的考试|成绩列表|计划完成情况/.test(body)) return JSON.stringify({ok:false, reason:'login'});
        var term = semester();
        if (mode === 'exams') {
            // 真正的考试安排表。表头可能含「考试日期/考试安排/考试地点/考场座位号」。
            var examTable = table(['课程序号','课程名称','考试日期','考试安排','考试地点','考场座位号']);
            // 批次下拉：Anke 教务的 name 不一定是 examBatch.id，用「文字含考试批次」或「有数字选项的 select」兜底识别。
            function findBatchSelect() {
                var named = document.querySelector('select[name="examBatch.id"], select[name="examBatchId"], select[name="examBatch"]');
                if (named) return named;
                var selects = document.querySelectorAll('select');
                // 1) name/id 含 exam+batch
                for (var i = 0; i < selects.length; i++) {
                    var nm = ((selects[i].name || '') + ' ' + (selects[i].id || '')).toLowerCase();
                    if (nm.indexOf('exam') >= 0 && nm.indexOf('batch') >= 0) return selects[i];
                }
                // 2) options 文本含「考试」（如「26-27-1期中考」「期末考试」）
                for (var k = 0; k < selects.length; k++) {
                    var hasExamOpt = Array.prototype.some.call(selects[k].options || [], function (o) { return /考试/.test(o.textContent || ''); });
                    if (hasExamOpt) return selects[k];
                }
                // 3) 附近文本含「考试批次」的 label → 通过 for= 关联或最近 select
                var labels = document.querySelectorAll('label,td,th,span');
                for (var l = 0; l < labels.length; l++) {
                    if (!/考试批次/.test(labels[l].textContent || '')) continue;
                    var htmlFor = labels[l].getAttribute('for');
                    if (htmlFor) {
                        var byFor = document.getElementById(htmlFor);
                        if (byFor && byFor.tagName === 'SELECT') return byFor;
                    }
                    var parent = labels[l].parentNode;
                    var near = parent ? parent.querySelector('select') : null;
                    if (near) return near;
                }
                // 4) 退而求其次：第一个 options 里有多个纯数字 value 的 select
                for (var j = 0; j < selects.length; j++) {
                    var nums = Array.prototype.filter.call(selects[j].options || [], function (o) { return /^\d+$/.test(o.value); });
                    if (nums.length >= 1) return selects[j];
                }
                return null;
            }
            var select = findBatchSelect();
            var batch = select && select.selectedOptions.length ? clean(select.selectedOptions[0].textContent) : '';
            var batches = select ? Array.prototype.map.call(select.options, function (e) { return {id:e.value, name:clean(e.textContent)}; }).filter(function (e) { return /^\d+$/.test(e.id); }) : [];
            // 页面上的学期标签（如「2026-2027学年第一学期」），用于核对是否为当前学期
            var termLabel = '';
            (Array.prototype.map.call(document.querySelectorAll('option,input,span,div,td,label'),function(e){return clean(e.textContent||e.value);})).forEach(function(t){ if(/^\d{4}\s*-\s*\d{4}\s*学年\s*[第]?[12一二]\s*学期$/.test(t) && !termLabel) termLabel = t; });
            if (!examTable) {
                // 首屏：只有批次下拉 + 课程表（课程序号/课程名称/课程类别/开课院系/学分）。
                // 此时返回 indexOnly，让 App 逐个批次 id 打开真正的考试安排表。
                var courseListTable = table(['课程序号','课程名称']) || table(['课程名称','开课院系']) || table(['课程名称','学分']);
                if (select) {
                    return JSON.stringify({ok:true,mode:mode,indexOnly:true,stage:'batch',semester:term,termLabel:termLabel,batches:batches,batchId:select.value,exams:[]});
                }
                if (courseListTable) return JSON.stringify({ok:true,mode:mode,indexOnly:true,stage:'nolist',semester:term,termLabel:termLabel,batches:[],batchId:(new URLSearchParams(location.search).get('examBatch.id')||''),exams:[]});
                return JSON.stringify({ok:false, reason:'not_ready', hasTable:!!table(['课程序号','课程名称']), title: clean(document.title)});
            }
            var exams = examTable.rows.filter(function (r) { return r.length >= 8 && r[0] && r[1]; }).map(function (r) {
                return {code:value(r,examTable.header,'课程序号'),name:value(r,examTable.header,'课程名称'),type:value(r,examTable.header,'考试类别'),date:value(r,examTable.header,'考试日期'),time:value(r,examTable.header,'考试安排'),room:value(r,examTable.header,'考试地点'),seat:value(r,examTable.header,'考场座位号'),status:value(r,examTable.header,'考试情况'),note:value(r,examTable.header,'其它说明'),batch:batch};
            });
            return JSON.stringify({ok:true, mode:mode, semester:term, termLabel:termLabel, batchId:select?select.value:(new URLSearchParams(location.search).get('examBatch.id')||''), batches:batches, exams:exams});
        }
        if (mode === 'grades') {
            var gradeTable = table(['课程名称','学分','最终','绩点']);
            if (!gradeTable) return JSON.stringify({ok:false, reason:body.indexOf('所有学期成绩')>=0?'needs_all_grades':'not_ready'});
            var grades = gradeTable.rows.filter(function (r) { return value(r,gradeTable.header,'课程名称') && /\d{4}\s*-\s*\d{4}/.test(r[0] || ''); }).map(function (r) {
                return {term:value(r,gradeTable.header,'学年学期'),code:value(r,gradeTable.header,'课程代码'),name:value(r,gradeTable.header,'课程名称'),type:value(r,gradeTable.header,'课程类别'),credits:value(r,gradeTable.header,'学分'),midterm:value(r,gradeTable.header,'期中成绩'),exam:value(r,gradeTable.header,'期末成绩'),usual:value(r,gradeTable.header,'平时成绩'),total:value(r,gradeTable.header,'总评成绩'),grade:value(r,gradeTable.header,'最终'),gpa:value(r,gradeTable.header,'绩点')};
            });
            var summaryTable = table(['学年度','学期','门数','总学分','平均绩点']);
            return JSON.stringify({ok:true,mode:mode,grades:grades,summaries:summaryTable?summaryTable.rows.filter(function(r){return r.length>=4&&r[0];}):[]});
        }
        if (mode === 'plan') {
            var planTable = table(['课程名称','要求学分','实修学分','成绩','是否通过']);
            if (!planTable) return JSON.stringify({ok:false,reason:'not_ready'});
            var allCells = Array.prototype.map.call(document.querySelectorAll('td'),function(e){return clean(e.innerText || e.textContent);});
            function pair(label) { for(var i=0;i<allCells.length-1;i++){if(allCells[i].replace(/[:：]/g,'')===label)return allCells[i+1];} return ''; }
            var planRows=planTable.rows.filter(function(r){return r.some(function(c){return !!c;});}).map(function(r){
                if(/^\d+$/.test(r[0] || '') && r.length>=7) return {kind:'course',code:r[1],name:r[2],required:r[3],earned:r[4],grade:r[5],passed:r[6],note:r[7] || ''};
                return {kind:'group',name:r[0],required:r[1]||'',earned:r[2]||'',note:r.slice(3).filter(Boolean).join(' ')};
            });
            var creditParts=pair('要求学分/实修学分').split('/').map(clean);
            return JSON.stringify({ok:true,mode:mode,plan:{studentId:pair('学号'),required:creditParts[0]||'',earned:creditParts[1]||'',gpa:pair('GPA'),audit:pair('审核结果'),auditTime:pair('审核时间'),note:pair('备注'),rows:planRows}});
        }
        return JSON.stringify({ok:false,reason:'unknown_mode'});
    } catch(e) { return JSON.stringify({ok:false,reason:'parse_error'}); }
}(__MODE__));
