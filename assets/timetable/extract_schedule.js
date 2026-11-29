(function () {
    function decodeJsString(value) {
        try {
            return JSON.parse('"' + value + '"');
        } catch (error) {
            return value;
        }
    }

    function formatWeeks(bits) {
        var weeks = [];
        for (var index = 1; index < bits.length; index += 1) {
            if (bits.charAt(index) === '1') {
                weeks.push(index);
            }
        }
        if (!weeks.length) {
            return '周次待定';
        }

        var ranges = [];
        var start = weeks[0];
        var previous = weeks[0];
        for (var i = 1; i <= weeks.length; i += 1) {
            var current = weeks[i];
            if (current === previous + 1) {
                previous = current;
                continue;
            }
            ranges.push(start === previous ? String(start) : start + '–' + previous);
            start = current;
            previous = current;
        }
        return '第' + ranges.join('、') + '周';
    }

    function addRuns(target, slotMap, base) {
        Object.keys(slotMap).forEach(function (dayKey) {
            var slots = slotMap[dayKey]
                .filter(function (value, index, values) {
                    return values.indexOf(value) === index;
                })
                .sort(function (left, right) {
                    return left - right;
                });

            if (!slots.length) {
                return;
            }

            var runStart = slots[0];
            var runEnd = slots[0];
            for (var i = 1; i <= slots.length; i += 1) {
                var slot = slots[i];
                if (slot === runEnd + 1) {
                    runEnd = slot;
                    continue;
                }
                var item = {};
                Object.keys(base).forEach(function (key) {
                    item[key] = base[key];
                });
                item.day = Number(dayKey) + 1;
                item.startSection = runStart + 1;
                item.endSection = runEnd + 1;
                target.push(item);
                runStart = slot;
                runEnd = slot;
            }
        });
    }

    try {
        var source = Array.prototype.map.call(document.scripts, function (script) {
            return script.textContent || '';
        }).filter(function (text) {
            return text.indexOf('new TaskActivity') >= 0;
        }).join('\n');

        if (!source) {
            return JSON.stringify({ok: false, reason: 'not_ready'});
        }

        var activityPattern = /activity\s*=\s*new TaskActivity\(\s*actTeacherId\.join\('\s*,\s*'\)\s*,\s*actTeacherName\.join\('\s*,\s*'\)\s*,\s*"((?:\\.|[^"\\])*)"\s*,\s*"((?:\\.|[^"\\])*)"\s*,\s*"((?:\\.|[^"\\])*)"\s*,\s*"((?:\\.|[^"\\])*)"\s*,\s*"([01]+)"/g;
        var matches = [];
        var match;
        while ((match = activityPattern.exec(source)) !== null) {
            matches.push({
                index: match.index,
                end: activityPattern.lastIndex,
                taskRef: decodeJsString(match[1]),
                displayName: decodeJsString(match[2]),
                roomId: decodeJsString(match[3]),
                roomName: decodeJsString(match[4]),
                weeks: match[5]
            });
        }

        if (!matches.length) {
            return JSON.stringify({ok: false, reason: 'not_ready'});
        }

        var items = [];
        matches.forEach(function (activity, activityIndex) {
            var nextIndex = activityIndex + 1 < matches.length
                ? matches[activityIndex + 1].index
                : source.length;
            var segment = source.substring(activity.end, nextIndex);
            var prefix = source.substring(Math.max(0, activity.index - 1800), activity.index);

            var teacher = '';
            var teacherPattern = /name\s*:\s*"((?:\\.|[^"\\])*)"/g;
            var teacherMatch;
            while ((teacherMatch = teacherPattern.exec(prefix)) !== null) {
                teacher = decodeJsString(teacherMatch[1]);
            }

            var taskNumber = activity.taskRef;
            var sequenceMatch = /\(([^()]*)\)$/.exec(activity.taskRef);
            var sequence = sequenceMatch ? sequenceMatch[1] : activity.taskRef;
            var courseName = activity.displayName;
            var sequenceSuffix = '(' + sequence + ')';
            if (courseName.slice(-sequenceSuffix.length) === sequenceSuffix) {
                courseName = courseName.slice(0, -sequenceSuffix.length);
            }

            var tailEnd = segment.indexOf(');');
            var constructorTail = tailEnd >= 0 ? segment.substring(0, tailEnd) : '';
            var quotedPattern = /"((?:\\.|[^"\\])*)"/g;
            var quotedMatch;
            var group = '';
            while ((quotedMatch = quotedPattern.exec(constructorTail)) !== null) {
                group = decodeJsString(quotedMatch[1]);
            }

            var slotMap = {};
            var slotPattern = /index\s*=\s*(\d+)\s*\*\s*unitCount\s*\+\s*(\d+)\s*;/g;
            var slotMatch;
            while ((slotMatch = slotPattern.exec(segment)) !== null) {
                var day = slotMatch[1];
                if (!slotMap[day]) {
                    slotMap[day] = [];
                }
                slotMap[day].push(Number(slotMatch[2]));
            }

            addRuns(items, slotMap, {
                taskRef: taskNumber,
                sequence: sequence,
                courseName: courseName,
                teacher: teacher,
                roomId: activity.roomId,
                roomName: activity.roomName,
                weeks: activity.weeks,
                weeksLabel: formatWeeks(activity.weeks),
                group: group
            });
        });

        items.sort(function (left, right) {
            return left.day - right.day || left.startSection - right.startSection;
        });

        var semesterInput = document.querySelector('input[id^="semesterBar"][id$="Semester"]');
        return JSON.stringify({
            ok: true,
            semester: semesterInput ? semesterInput.value : '',
            items: items
        });
    } catch (error) {
        return JSON.stringify({
            ok: false,
            reason: 'parse_error',
            message: String(error && error.message ? error.message : error)
        });
    }
}());
